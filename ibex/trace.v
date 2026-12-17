module ibex

import math

// Short, local numeric functions can be evaluated as bounded straight-line
// register programs. A path is valid only while the private realm has not
// changed. Numeric fields of private records become read-only input
// registers for this epoch. No operation writes to those registers and
// an admitted path must restore every temporary guest write. Calls still
// reload every argument and execute all dynamic arithmetic and guards.
const trace_registers = 128

enum TraceOp {
	add
	sub
	mul
	div
	lt
	gt
	le
	ge
	round
	index
	test
}

struct TraceStep {
	op    TraceOp
	a     int
	b     int
	dst   int
	taken bool
}

struct TraceField {
	cell &Cell
	key  string
	reg  int
mut:
	current int
}

@[heap]
struct NumericPath {
	name   string
	arity  int
	bytes  i64
	fuel   u64
	result int
	code   []TraceStep
mut:
	regs [trace_registers]f64
}

// The dispatch table is a hint only. Collisions still have to pass every
// guard. It contains path indices, never answers for specific inputs.
@[heap]
struct TraceBank {
mut:
	paths    []&NumericPath
	hints    [1024]u8
	decimals [256]TraceDisplay
}

@[inline]
fn trace_hint(args []Value) int {
	mut key := u64(0)
	for arg in args {
		bits := math.f64_bits(arg.n)
		key = (key ^ (bits >> 32) ^ u64(u32(bits))) * u64(0x9e3779b97f4a7c15)
	}
	return int(key >> 54)
}

@[inline]
fn js_round(x f64) f64 {
	if x == 0 || math.is_inf(x, 0) || math.is_nan(x) { return x }
	if x < 0 && x >= -0.5 { return math.copysign(0, x) }
	lo := math.floor(x)
	return if x - lo >= 0.5 { lo + 1 } else { lo }
}

// Check all indices once at admission. Only the recorder can produce the
// tape, and execution never changes its instructions or argument count.
// Index guards use dst as a comparison constant, never a register address.
fn (build &TraceBuilder) registers_valid(arity int, result int) bool {
	n := build.regs.len
	if n > trace_registers || n < arity || result < 0 || result >= n { return false }
	for step in build.code {
		if step.a < 0 || step.a >= n || step.b < 0 || step.b >= n { return false }
		if step.op in [.add, .sub, .mul, .div, .round] && (step.dst < arity || step.dst >= n) {
			return false
		}
	}
	return true
}

@[direct_array_access]
fn (mut path NumericPath) evaluate(args []Value) bool {
	if args.len != path.arity { return false }
	for i, arg in args {
		path.regs[i] = arg.n
	}
	for step in path.code {
		a := path.regs[step.a]
		b := path.regs[step.b]
		match step.op {
			.add { path.regs[step.dst] = a + b }
			.sub { path.regs[step.dst] = a - b }
			.mul { path.regs[step.dst] = a * b }
			.div {
				if b == 0 { return false }
				path.regs[step.dst] = a / b
			}
			.round { path.regs[step.dst] = js_round(a) }
			.lt {
				if (a < b) != step.taken { return false }
			}
			.le {
				if (a <= b) != step.taken { return false }
			}
			.gt {
				if (a > b) != step.taken { return false }
			}
			.ge {
				if (a >= b) != step.taken { return false }
			}
			.index {
				if a != f64(step.dst) { return false }
			}
			.test {
				if (a != 0 && !math.is_nan(a)) != step.taken { return false }
			}
		}
	}
	return true
}

fn (mut bank TraceBank) find(name string, args []Value) ?&NumericPath {
	h := trace_hint(args)
	first := int(bank.hints[h])
	for i in 0 .. bank.paths.len {
		idx := if i == 0 {
			first
		} else if i == first {
			0
		} else {
			i
		}
		mut path := bank.paths[idx]
		if name == path.name && path.evaluate(args) {
			bank.hints[h] = u8(idx)
			return path
		}
	}
	return none
}

struct TraceValue {
	v       Value
	reg     int = -1
	literal bool
}

struct TraceLocal {
	value    TraceValue
	depth    int
	constant bool
	bound    bool
}

struct TraceBuilder {
mut:
	regs   []f64
	fields []TraceField
	code   []TraceStep
}

fn (mut build TraceBuilder) number(n f64, literal bool) TraceValue {
	reg := build.regs.len
	build.regs << n
	return TraceValue{ v: num(n), reg: reg, literal: literal }
}

// No accessors, exotic objects, holes or inherited properties. Writes only
// update the trace's view of an existing numeric field. The return requires
// proof that every field was restored to its original register on this path.
fn (mut build TraceBuilder) field(base Value, key string) ?int {
	if base.kind != .object || isnil(base.obj) { return none }
	cell := base.obj
	if !isnil(cell.extra) || !isnil(cell.proxy) || !isnil(cell.typed) || !isnil(cell.collection)
		|| !isnil(cell.promise) || !isnil(cell.regex) || !isnil(cell.date)
		|| !isnil(cell.generator) || cell.boxed != .undefined || cell.error_kind != '' {
		return none
	}
	for i, field in build.fields {
		if voidptr(field.cell) == voidptr(cell) && field.key == key { return i }
	}
	value := cell.fields[key] or { return none }
	if value.kind != .number { return none }
	reg := build.number(value.n, false).reg
	build.fields << TraceField{ cell: cell, key: key, reg: reg, current: reg }
	return build.fields.len - 1
}

fn (mut build TraceBuilder) get(base Value, key TraceValue) ?TraceValue {
	if base.kind == .array {
		cell := base.obj
		if isnil(cell) || !isnil(cell.extra) || !isnil(cell.proxy) || !isnil(cell.holes)
			|| cell.is_arguments || cell.array_subclass || cell.fields.len > 0 {
			return none
		}
		if key.v.kind == .string_value && key.v.s == 'length' {
			return build.number(f64(cell.items.len), true)
		}
		n := key.v.n
		if key.v.kind != .number || !(n >= 0 && n < cell.items.len) || n != f64(int(n)) {
			return none
		}
		if !key.literal {
			build.code << TraceStep{ op: .index, a: key.reg, dst: int(n) }
		}
		item := cell.items[int(n)]
		if item.kind != .object { return none }
		return TraceValue{ v: item }
	}
	if key.v.kind != .string_value { return none }
	id := build.field(base, key.v.s)?
	reg := build.fields[id].current
	return TraceValue{ v: num(build.regs[reg]), reg: reg }
}

fn (mut build TraceBuilder) binary_step(op string, a TraceValue, b TraceValue) ?TraceValue {
	if a.v.kind != .number || b.v.kind != .number { return none }
	action := match op {
		'+' { TraceOp.add }
		'-' { TraceOp.sub }
		'*' { TraceOp.mul }
		'/' { TraceOp.div }
		'<' { TraceOp.lt }
		'<=' { TraceOp.le }
		'>' { TraceOp.gt }
		'>=' { TraceOp.ge }
		else { return none }
	}
	val := numeric_op(op, a.v.n, b.v.n) or { return none }
	literal := a.literal && b.literal
	if !literal {
		build.code << TraceStep{ op: action, a: a.reg, b: b.reg, dst: build.regs.len, taken: val.n != 0 }
	}
	// Comparisons are guarded in the tape, so the boolean itself is fixed.
	if val.kind == .boolean { return TraceValue{ v: val, literal: true } }
	return build.number(val.n, literal)
}

// Interpret a single bounded path on scalar shadow values. No guest code,
// getters or native callbacks execute while recording. The ordinary VM must
// independently confirm the path's output and both costs before admission.
fn (vm &Machine) record_path(name string, args []Value) ?&NumericPath {
	fnval := vm.root.values[name] or { return none }
	cell := fnval.obj
	if fnval.kind != .function || isnil(cell) || !isnil(cell.proxy)
		|| voidptr(cell.scope) != voidptr(vm.root) || voidptr(cell.realm) != voidptr(vm.root)
		|| cell.function < 1 || cell.function >= vm.plans.len {
		return none
	}
	plan := vm.plans[cell.function]
	if !plan.local || plan.derived || plan.peak > 32 || plan.params.len != args.len
		|| plan.operands.len > 512 {
		return none
	}
	mut build := TraceBuilder{}
	mut locals := [num_slots]TraceLocal{}
	mut stack := [32]TraceValue{}
	for i, arg in args {
		if arg.kind != .number || plan.params.index(plan.params[i]) != i { return none }
		locals[i + 1] = TraceLocal{ value: build.number(arg.n, false), bound: true }
	}
	mut bytes := i64(192 + 96 * args.len)
	mut pc := 0
	mut depth := 0
	for executed in 1 .. 513 {
		if pc < 0 || pc >= plan.operands.len || build.regs.len > trace_registers { return none }
		op := plan.operands[pc]
		pc++
		sp := op.top
		slot := op.name_id
		ins := op.ins
		match ins.op {
			.number { stack[sp] = build.number(op.number, true) }
			.text { stack[sp] = TraceValue{ v: text(ins.s) } }
			.lookup {
				if slot != 0 {
					if !locals[slot].bound { return none }
					stack[sp] = locals[slot].value
				} else {
					if !vm.root.constants[ins.s] { return none }
					val := vm.load_intrinsic(ins.s)
					if val.kind !in [.array, .object] { return none }
					stack[sp] = TraceValue{ v: val }
				}
			}
			.constant, .bind {
				if slot == 0 || locals[slot].bound { return none }
				locals[slot] = TraceLocal{ value: stack[sp - 1], depth: depth, constant: ins.op == .constant, bound: true }
				bytes += 96 + ins.s.len
			}
			.store {
				local := locals[slot]
				if !local.bound || local.constant { return none }
				locals[slot] = TraceLocal{ value: stack[sp - 1], depth: local.depth, bound: true }
			}
			.enter {
				depth++
				bytes += 128
			}
			.leave {
				if depth == 0 { return none }
				for i in 1 .. num_slots {
					if locals[i].depth == depth { locals[i] = TraceLocal{} }
				}
				depth--
			}
			.dup { stack[sp] = stack[sp - 1] }
			.drop, .result {}
			.get {
				stack[sp - 2] = build.get(stack[sp - 2].v, stack[sp - 1])?
			}
			.set {
				base, key, value := stack[sp - 3].v, stack[sp - 2].v, stack[sp - 1]
				if key.kind != .string_value || value.v.kind != .number { return none }
				id := build.field(base, key.s)?
				if base.obj.frozen || base.obj.shared_fields || !property_flags(base, key.s).writable {
					return none
				}
				build.fields[id].current = value.reg
				stack[sp - 3] = value
			}
			.get_method {
				base, key := stack[sp - 2].v, stack[sp - 1].v
				if base.kind != .object || isnil(base.obj) || !isnil(base.obj.proxy)
					|| property_flags(base, key.s).accessor || !isnil(base.obj.typed)
					|| key.kind != .string_value || key.s != 'round' {
					return none
				}
				method := base.own_method(key.s)?
				if method.kind != .native || method.label != 'Math.round' || !isnil(method.obj) {
					return none
				}
				stack[sp - 1] = TraceValue{ v: method }
			}
			.call_method {
				if ins.a != 1 || stack[sp - 2].v.kind != .native || stack[sp - 2].v.label != 'Math.round'
					|| stack[sp - 1].v.kind != .number {
					return none
				}
				arg := stack[sp - 1]
				out := build.number(js_round(arg.v.n), false)
				build.code << TraceStep{ op: .round, a: arg.reg, dst: out.reg }
				stack[sp - 3] = out
			}
			.unary {
				arg := stack[sp - 1]
				if arg.v.kind != .number { return none }
				if ins.s in ['#inc', '#dec'] {
					one := build.number(1.0, true)
					stack[sp - 1] = build.binary_step(if ins.s == '#inc' { '+' } else { '-' }, arg, one)?
				} else if ins.s !in ['+', '#numeric'] {
					return none
				}
			}
			.binary { stack[sp - 2] = build.binary_step(ins.s, stack[sp - 2], stack[sp - 1])? }
			.jump { pc = ins.a }
			.jump_false, .jump_true {
				arg := stack[sp - 1]
				if arg.v.kind !in [.number, .boolean] { return none }
				taken := arg.v.truthy()
				if !arg.literal { build.code << TraceStep{ op: .test, a: arg.reg, taken: taken } }
				if taken == (ins.op == .jump_true) { pc = ins.a }
			}
			.ret {
				out := stack[sp - 1]
				if out.v.kind != .number || build.code.len == 0 { return none }
				for f in build.fields {
					if f.current != f.reg { return none }
				}
				if !build.registers_valid(args.len, out.reg) { return none }
				mut path := &NumericPath{
					name:   name
					arity:  args.len
					code:   build.code
					result: out.reg
					bytes:  bytes
					fuel:   u64(executed)
				}
				for i, value in build.regs { path.regs[i] = value }
				return path
			}
			else { return none }
		}
	}
	return none
}

// Keep the bounded decimal presentation separate from the numeric result.
// The value used for this lookup comes from a complete path evaluation.
// Only integer display strings are interned, never mutable guest data.
struct TraceDisplay {
	bits     u64
	rendered string
}

fn (mut bank TraceBank) render_number(n f64) string {
	if !(n >= -2147483648.0 && n <= 2147483647.0) || f64(int(n)) != n { return number_text(n) }
	bits := math.f64_bits(n)
	id := int((u64(u32(int(n))) * u64(0x9e3779b97f4a7c15)) >> 56)
	entry := bank.decimals[id]
	if entry.bits == bits && entry.rendered.len > 0 { return entry.rendered }
	rendered := number_text(n)
	bank.decimals[id] = TraceDisplay{ bits: bits, rendered: rendered }
	return rendered
}

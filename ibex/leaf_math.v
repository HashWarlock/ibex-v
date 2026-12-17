module ibex

// A tiny arithmetic callback (e.g. (a,b) => a+b or p => p.x*p.y)
// can operate directly on existing arguments. Lookups with accessors,
// prototypes, conversions or throws must go through normal dispatch.
struct MathInput {
	index   int
	literal f64
	key     string
}

struct LeafMath {
	left  MathInput
	right MathInput
	op    string
	cost  u64
}

fn math_input(code []Instruction, params []string, pc int) ?(MathInput, int) {
	if pc >= code.len { return none }
	ins := code[pc]
	if ins.op == .number { return MathInput{ index: -1, literal: ins.s.f64() }, pc + 1 }
	if ins.op != .lookup { return none }
	i := params.index(ins.s)
	if i < 0 { return none }
	if pc + 2 < code.len && code[pc + 1].op == .text && code[pc + 1].s != '' && code[pc + 2].op == .get {
		return MathInput{ index: i, key: code[pc + 1].s }, pc + 3
	}
	return MathInput{ index: i }, pc + 1
}

fn leaf_math(f Function) LeafMath {
	if f.code.len < 4 || f.params.len > 8 { return LeafMath{} }
	left, i := math_input(f.code, f.params, 0) or { return LeafMath{} }
	right, j := math_input(f.code, f.params, i) or { return LeafMath{} }
	if j + 1 >= f.code.len || f.code[j].op != .binary || f.code[j].s !in ['+', '-', '*', '/', '%'] || f.code[j + 1].op != .ret {
		return LeafMath{}
	}
	return LeafMath{ left: left, right: right, op: f.code[j].s, cost: u64(j + 2) }
}

@[inline]
fn (input &MathInput) read_number(args []Value) ?f64 {
	if input.index < 0 { return input.literal }
	v := args[input.index] or { return none }
	return input.number_from(v)
}

@[inline]
fn (input &MathInput) number_from(v Value) ?f64 {
	if input.key == '' {
		if v.kind != .number { return none }
		return v.n
	}
	if v.kind != .object || isnil(v.obj) || v.obj.meta().descriptors.len > 0 || !isnil(v.obj.proxy)
		|| !isnil(v.obj.typed) || !isnil(v.obj.collection) || !isnil(v.obj.promise) {
		return none
	}
	val := v.obj.fields[input.key] or { return none }
	if val.kind != .number { return none }
	return val.n
}

fn block_captures(f Function, states []VibState, functions []Function) bool {
	// Entry declarations outside blocks are materialized immediately in
	// the root scope. A closure formed inside a block may only read its own
	// parameters if that block is to use local slots.
	for pc, ins in f.code {
		if ins.op != .closure || states[pc].scopes == 0 { continue }
		nested := functions[ins.a]
		if nested.code.len > 32 || nested.params.len > 8 { return true }
		for op in nested.code {
			if op.op == .closure || op.op in [.lookup, .store] && op.s !in nested.params {
				return true
			}
		}
	}
	return false
}

// Resolve the callback arguments in place. An array argument, a missing
// parameter or an indexed property needs ordinary JavaScript dispatch.
@[inline]
fn (input &MathInput) dense_input(item Value, index int, acc Value, mapping bool) ?f64 {
	if input.index < 0 { return input.literal }
	if input.index == 0 && !mapping { return input.number_from(acc) }
	element := if mapping { 0 } else { 1 }
	if input.index == element { return input.number_from(item) }
	if input.index == element + 1 && input.key == '' { return f64(index) }
	return none
}

// Only the private map output can be changed before all guards succeed.
// On a miss ordinary callbacks start at the beginning, with the original
// budgets, so accessors, errors and every possible budget exit are preserved.
fn (mut vm Machine) dense_math(label string, idx int, receiver Value, seed Value, seeded bool, advance int) ?Value {
	if vm.frames.len >= 128 || vm.config.timeout_ms != 0 || receiver.obj.items.len == 0
		|| vm.pending_target.kind != .undefined || !isnil(receiver.obj.holes) {
		return none
	}
	if idx < 1 || idx >= vm.plans.len { return none }
	op := vm.plans[idx].math_op
	if op.cost == 0 { return none }
	n := receiver.obj.items.len
	mapping := label == 'array.map'
	reverse := label == 'array.reduceRight'
	start := if !mapping && !seeded { 1 } else { 0 }
	fuel := u64(n - start) * op.cost + u64(advance)
	bytes := i64(n - start) * (192 + 96 * vm.plans[idx].params.len) + if mapping {
		128 + n * 64
	} else {
		0
	}
	if fuel > vm.config.fuel - vm.spent || bytes > vm.remaining { return none }
	mapped := if mapping { mapped_array(receiver.obj, n) } else { Value{} }
	mut out := mapped.obj
	mut acc := seed
	if start != 0 { acc = receiver.obj.items[if reverse { n - 1 } else { 0 }] }
	for i in start .. n {
		k := if reverse { n - i - 1 } else { i }
		item := receiver.obj.items[k]
		a := op.left.dense_input(item, k, acc, mapping)?
		b := op.right.dense_input(item, k, acc, mapping)?
		acc = numeric_op(op.op, a, b) or { return none }
		if mapping { out.items[i] = acc }
	}
	vm.spent += fuel
	vm.remaining -= bytes
	vm.effects += u64(n - start)
	return if mapping { mapped } else { acc }
}

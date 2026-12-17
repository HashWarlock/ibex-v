module ibex

// Lower a single-path loop to operations on unboxed numbers. The original
// bytecode remains authoritative at entry, every side exit and every error.
// Unsupported control flow, coercions, calls and escaping scopes stay in the VM.
enum MathAction {
	move
	add
	sub
	mul
	rem
	rem_lit
	inc
	dec
}

struct MathStep {
	op      MathAction
	dst     int
	a       int
	b       int
	literal f64
}

const numeric_literals = 64
const numeric_regs = numeric_literals + 64
const numeric_result = numeric_literals - 1
const numeric_limit = numeric_literals - 2

@[heap]
struct NumericLoop {
	root_names   []string
	leaf_id      int
	counter      int
	limit        int
	bound        f64
	compare      string
	instructions u64
	bytes        i64
	steps        []MathStep
	literals     []f64
	output       int
	reads        u32
	writes       u32
	rebind       int
	result       bool
}

// A bounded trace follows unconditional jumps through the loop body and
// update. Reject inner branches. A single call may be represented by a
// previously observed, guarded numeric leaf. Its first invocation and all
// cache misses execute the original bytecode.
fn numeric_loop(ops []Operand, start int, root_names []string) ?&NumericLoop {
	if start + 4 >= ops.len || ops[start].top != 0 || ops[start].ins.op != .lookup
		|| ops[start + 1].ins.op !in [.number, .lookup] || ops[start + 2].ins.op != .binary
		|| ops[start + 3].ins.op != .jump_false {
		return none
	}
	cmp := ops[start + 2].ins.s
	if cmp !in ['<', '>', '<=', '>='] { return none }
	counter := ops[start].name_id
	bound := ops[start + 1]
	if counter == 0 || (bound.ins.op == .lookup && bound.name_id == 0) { return none }
	mut read := u32(1) << counter
	if bound.name_id > 0 { read |= u32(1) << bound.name_id }
	mut write := u32(0)
	mut regs := NumericRegisters{}
	mut pc := start + 4
	mut cost := 4
	mut depth := 0
	mut rebind := 0
	mut leaf_id := 0
	mut bytes := 0
	for pc != start {
		if cost >= 128 || pc >= ops.len { return none }
		op := ops[pc]
		if op.top < 0 || op.top >= numeric_limit - num_slots { return none }
		sp := num_slots + op.top
		id := op.name_id
		cost++
		pc++
		match op.ins.op {
			.jump { pc = op.ins.a }
			.enter {
				depth++
				bytes += 128
			}
			.leave {
				if depth == 0 { return none }
				depth--
			}
			.lookup {
				if id == 0 { return none }
				if pc < ops.len && ops[pc].ins.op == .call && ops[pc].ins.a == 0 {
					if root_names.len == 0 || leaf_id != 0 { return none }
					leaf_id = id
					regs.stack[sp] = id
					pc++
					cost++
					continue
				}
				read |= u32(1) << id
				if op.fast == .rebind {
					if depth != 0 || rebind != 0 { return none }
					rebind = id
					cost += 3
					pc += 3
					bytes += 224 + op.ins.s.len
				} else if op.fast == .update {
					write |= u32(1) << id
					regs.preserve(id, sp)
					regs.steps << MathStep{
						op:      if ops[pc + 2].ins.s == '#inc' {
							MathAction.inc
						} else {
							MathAction.dec
						}
						dst:     id
						literal: 1
					}
					cost += 6
					pc += 6
				} else if op.fast == .postfix {
					write |= u32(1) << id
					regs.preserve(id, sp)
					regs.steps << MathStep{
						op:      if ops[pc + 3].ins.s == '+' {
							MathAction.inc
						} else {
							MathAction.dec
						}
						dst:     id
						literal: ops[pc + 2].number
					}
					cost += 7
					pc += 7
				} else {
					regs.stack[sp] = id
				}
			}
			.number {
				reg := numeric_literals + regs.literals.len
				if reg >= numeric_regs { return none }
				regs.stack[sp] = reg
				regs.literals << op.number
			}
			.binary {
				a, b := regs.stack[sp - 2], regs.stack[sp - 1]
				mut action := match op.ins.s {
					'+' { MathAction.add }
					'-' { MathAction.sub }
					'*' { MathAction.mul }
					'%' { MathAction.rem }
					else { return none }
				}
				if action == .rem && b >= numeric_literals {
					k := regs.literals[b - numeric_literals]
					if k >= 1 && k <= 4294967295.0 && f64(u32(k)) == k { action = .rem_lit }
				}
				regs.steps << MathStep{ op: action, dst: sp - 2, a: a, b: b }
				regs.stack[sp - 2] = sp - 2
			}
			.store {
				if id == 0 { return none }
				write |= u32(1) << id
				regs.assign(id, sp - 1)
			}
			.result {
				src := regs.stack[sp - 1]
				if src == sp - 1 { regs.assign(numeric_result, sp - 1) }
				regs.output = regs.stack[sp - 1]
			}
			.drop {}
			else { return none }
		}
	}
	if depth != 0 || write == 0 { return none }
	if leaf_id != 0 && (read | write) & (u32(1) << leaf_id) != 0 { return none }
	// Check every register once on the private trace. Bytecode and guest
	// values cannot supply indexes to the direct dispatch below.
	if counter <= 0 || counter >= num_slots || bound.name_id < 0 || bound.name_id >= num_slots {
		return none
	}
	for step in regs.steps {
		if step.dst <= 0 || step.dst >= numeric_literals || step.a < 0 || step.a >= numeric_regs
			|| step.b < 0 || step.b >= numeric_regs {
			return none
		}
	}
	return &NumericLoop{
		root_names:   root_names
		leaf_id:      leaf_id
		counter:      counter
		limit:        bound.name_id
		bound:        bound.number
		compare:      cmp
		reads:        read | write
		writes:       write
		steps:        regs.steps
		literals:     regs.literals
		output:       regs.output
		instructions: u64(cost)
		bytes:        bytes
		rebind:       rebind
		result:       regs.output != 0
	}
}

fn (mut vm Machine) run_numeric_loop(loop &NumericLoop, mut locals Locals, mut completion Value) {
	mut r := [numeric_regs]f64{}
	r[numeric_limit] = loop.bound
	limit := if loop.limit > 0 { loop.limit } else { numeric_limit }
	mut cost := loop.instructions
	mut bytes := loop.bytes
	if loop.leaf_id != 0 {
		if isnil(vm.leaf.callee) || locals.heads[loop.leaf_id] != 0 || vm.frames.len >= 128 || vm.native_depth != 0 {
			return
		}
		fn_val := vm.root.values[loop.root_names[loop.leaf_id]] or { return }
		if fn_val.kind != .function || voidptr(fn_val.obj) != voidptr(vm.leaf.callee) { return }
		if vm.leaf.fuel > max_u64 - cost { return }
		cost += vm.leaf.fuel
		bytes += vm.leaf.bytes
		r[loop.leaf_id] = vm.leaf.value.n
	}
	for i in 1 .. num_slots {
		mask := u32(1) << i
		if loop.reads & mask == 0 { continue }
		slot := locals.heads[i]
		if slot == 0 {
			if i >= loop.root_names.len || loop.rebind == i { return }
			key := loop.root_names[i]
			val := vm.root.values[key] or { return }
			if val.kind != .number || (loop.writes & mask != 0 && vm.root.constants[key]) { return }
			r[i] = val.n
			continue
		}
		if locals.items[slot].value.kind != .number { return }
		if loop.writes & mask != 0 && locals.items[slot].constant { return }
		if loop.rebind == i && (slot != locals.len || locals.items[slot].depth != locals.depth
			|| locals.items[slot].constant || (slot > 1 && locals.items[slot - 1].depth == locals.depth)) {
			return
		}
		r[i] = locals.items[slot].value.n
	}
	mut iterations := (vm.config.fuel - vm.spent) / cost
	if bytes > 0 && u64(vm.remaining / bytes) < iterations {
		iterations = u64(vm.remaining / bytes)
	}
	for i, k in loop.literals { r[numeric_literals + i] = k }
	n := unsigned_iterations(loop, mut r, limit, iterations) or {
		number_iterations(loop, mut r, limit, iterations)
	}
	if n == 0 { return }
	vm.spent += n * cost
	if bytes > 0 { vm.remaining -= i64(n) * bytes }
	for i in 1 .. num_slots {
		if loop.writes & (u32(1) << i) == 0 { continue }
		slot := locals.heads[i]
		if slot == 0 {
			mut root := vm.root
			root.values[loop.root_names[i]] = num(r[i])
		} else {
			locals.items[slot].value = num(r[i])
		}
	}
	if loop.result { completion = num(r[loop.output]) }
}

// All operands, the counter and the bound register are checked by numeric_loop.
@[direct_array_access]
fn number_iterations(loop &NumericLoop, mut r [numeric_regs]f64, limit int, iterations u64) u64 {
	ascending := loop.compare[0] == `<`
	inclusive := loop.compare.len == 2
	mut n := u64(0)
	for n < iterations {
		a, b := r[loop.counter], r[limit]
		proceed := if ascending {
			if inclusive { a <= b } else { a < b }
		} else {
			if inclusive { a >= b } else { a > b }
		}
		if !proceed { break }
		for step in loop.steps {
			r[step.dst] = match step.op {
				.move { r[step.a] }
				.add { r[step.a] + r[step.b] }
				.sub { r[step.a] - r[step.b] }
				.mul { r[step.a] * r[step.b] }
				.rem { number_remainder(r[step.a], r[step.b]) }
				.rem_lit { literal_remainder(r[step.a], r[step.b]) }
				.inc { r[step.dst] + step.literal }
				.dec { r[step.dst] - step.literal }
			}
		}
		n++
	}
	return n
}

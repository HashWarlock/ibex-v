module ibex

// Hoist a loop-invariant numeric term out of a counted reduction. Only the
// term is reused. The final addition/subtraction still executes in order on
// every iteration, preserving rounding, signed zeros and the completion.
@[heap]
struct Reduction {
	counter     int
	limit       f64
	accumulator int
	name        string
	combine     int
	add         bool
	result      bool
}

// Verify the compiler's lexical for-loop update. The body must be a single
// basic block with block-private temporaries and one outward scalar write.
// No source identifier, literal value or particular callable is assumed.
fn reduction_plan(ops []Operand, h int) ?&Reduction {
	if h + 18 >= ops.len || ops[h].top != 0 || ops[h].ins.op != .lookup
		|| ops[h + 1].ins.op != .number || ops[h + 2].ins.op != .binary || ops[h + 2].ins.s != '<'
		|| ops[h + 3].ins.op != .jump_false || ops[h + 4].ins.op != .jump {
		return none
	}
	counter := ops[h].name_id
	bound := ops[h + 1].number
	start, end := ops[h + 4].ins.a, ops[h + 3].ins.a
	if counter == 0 || !(bound >= 1 && bound <= 2147483647.0) || f64(int(bound)) != bound
		|| start != h + 17 || end > ops.len || end - start < 9 || end - start > 192
		|| ops[start].ins.op != .enter || ops[end - 1].ins.op != .jump || ops[end - 1].ins.a != h + 5
		|| ops[end - 2].ins.op != .leave || ops[end - 3].ins.op !in [.result, .drop]
		|| ops[end - 4].ins.op != .store || ops[end - 5].ins.op != .binary
		|| ops[end - 5].ins.s !in ['+', '-'] || ops[end - 5].top != 2 {
		return none
	}
	if ops[h + 5].fast != .rebind || ops[h + 5].name_id != counter
		|| ops[h + 9].fast != .update || ops[h + 9].name_id != counter
		|| ops[h + 12].ins.s != '#inc' || ops[h + 16].ins.op != .jump || ops[h + 16].ins.a != h {
		return none
	}
	acc := ops[end - 4].name_id
	if acc == 0 || acc == counter { return none }
	mut read := false
	for pc in start + 1 .. end - 5 {
		op := ops[pc]
		take, _ := vib_effect(op.ins)
		if read && op.top <= take { return none }
		match op.ins.op {
			.lookup {
				if op.name_id == counter { return none }
				if op.name_id == acc {
					if read || op.top != 0 { return none }
					read = true
				}
			}
			.bind, .constant {
				if op.name_id in [counter, acc] || op.name_id == 0 { return none }
			}
			.binary {
				if op.ins.s !in ['+', '-', '*', '/', '%'] { return none }
			}
			.number, .text, .yes, .no, .nil_value, .undefined, .get, .get_method, .closure,
			.call_method, .object_new, .array_new, .drop, .dup {
			}
			else { return none }
		}
	}
	if !read { return none }
	return &Reduction{
		counter:     counter
		limit:       bound
		accumulator: acc
		name:        ops[end - 4].ins.s
		combine:     end - 5
		add:         ops[end - 5].ins.s == '+'
		result:      ops[end - 3].ins.op == .result
	}
}

// This probe is private to one active frame. Normal calls, non-inlined
// closures, coercions and property lookups that could reach user code cancel
// it. Only a completed, pure trip establishes the term and exact costs.
struct ReductionProbe {
mut:
	plan     &Reduction = unsafe { nil }
	fuel     u64
	bytes    i64
	term     f64
	observed bool
}

fn (mut vm Machine) reduce_trips(plan &Reduction, mut probe ReductionProbe, mut locals Locals, mut completion Value) {
	// Check both ends of a trip. Rebinding the counter drops its scope,
	// so an additional binding there could change the very next term.
	id := locals.heads[plan.counter]
	if id == 0 || id != locals.len || locals.items[id].constant || locals.items[id].depth != locals.depth
		|| (id > 1 && locals.items[id - 1].depth >= locals.depth) {
		probe.plan = unsafe { nil }
		return
	}
	slot := locals.heads[plan.accumulator]
	if (slot == 0 && vm.root.constants[plan.name]) || (slot != 0 && locals.items[slot].constant) {
		probe.plan = unsafe { nil }
		return
	}
	if voidptr(probe.plan) == voidptr(plan) && probe.observed {
		cost := vm.spent - probe.fuel
		bytes := probe.bytes - vm.remaining
		vm.repeat_reduction(plan, probe.term, cost, bytes, mut locals, mut completion)
	}
	probe = ReductionProbe{ plan: plan, fuel: vm.spent, bytes: vm.remaining }
}

fn (mut vm Machine) repeat_reduction(plan &Reduction, term f64, cost u64, bytes i64, mut locals Locals, mut completion Value) {
	if cost == 0 || bytes <= 0 { return }
	id := locals.heads[plan.counter]
	index := locals.items[id].value
	if index.kind != .number || !(index.n >= 0 && index.n < plan.limit)
		|| f64(int(index.n)) != index.n {
		return
	}
	slot := locals.heads[plan.accumulator]
	val := if slot == 0 {
		vm.root.values[plan.name] or { return }
	} else {
		locals.items[slot].value
	}
	if val.kind != .number { return }
	mut trips := u64(plan.limit - index.n)
	if trips > (vm.config.fuel - vm.spent) / cost { trips = (vm.config.fuel - vm.spent) / cost }
	if trips > u64(vm.remaining / bytes) { trips = u64(vm.remaining / bytes) }
	if trips == 0 { return }
	mut n := val.n
	for _ in u64(0) .. trips { n = if plan.add { n + term } else { n - term } }
	locals.items[id].value = num(index.n + f64(trips))
	if slot == 0 {
		mut root := vm.root
		root.values[plan.name] = num(n)
	} else {
		locals.items[slot].value = num(n)
	}
	if plan.result { completion = num(n) }
	vm.spent += trips * cost
	vm.remaining -= i64(trips) * bytes
}

module ibex

struct ArrayCallResult {
	value   Value
	advance int
}

// A literal callback cannot escape if the next call invokes a built-in on
// this exact array, the only other argument is a literal, and dense_math
// proves that every callback just reads numbers. Any miss leaves the stack,
// effects, fuel and allocation budget untouched. The closure instruction's
// own costs have already been charged by dispatch_frame.
fn (mut vm Machine) inline_array_call(ops []Operand, pc int, idx int, stack []Value, sp int) ?ArrayCallResult {
	callee := stack[sp - 1]
	if callee.kind != .native || callee.label !in ['array.map', 'array.reduce', 'array.reduceRight']
		|| vm.native_depth >= 32 {
		return none
	}
	receiver := stack[sp - 2]
	if receiver.kind != .array || isnil(receiver.obj) || voidptr(receiver.obj) != voidptr(callee.obj)
		|| 'length' in receiver.obj.fields {
		return none
	}
	seeded := ops[pc].ins.op == .number
	call := if seeded { pc + 1 } else { pc }
	if call >= ops.len || ops[call].ins.op != .call_method || ops[call].ins.a != call - pc + 1 {
		return none
	}
	seed := if seeded { num(ops[pc].number) } else { Value{} }
	advance := call - pc + 1
	result := vm.dense_math(callee.label, idx, receiver, seed, seeded, advance)?
	vm.forget_leaf()
	return ArrayCallResult{ value: result, advance: advance }
}

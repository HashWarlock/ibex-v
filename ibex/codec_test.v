module ibex

fn vib_ins(op Op) Instruction {
	return Instruction{ op: op, line: 1 }
}

fn vib_arg(op Op, a int) Instruction {
	return Instruction{ op: op, a: a, line: 1 }
}

fn vib_str(op Op, s string) Instruction {
	return Instruction{ op: op, s: s, line: 1 }
}

fn vib_program(code []Instruction) Program {
	return Program{ functions: [Function{ code: code }] }
}

fn vib_reject(code []Instruction) {
	encode(vib_program(code)) or {
		assert err.msg().starts_with('VIB:')
		return
	}
	assert false, 'unexpectedly verified ${code}'
}

fn vib_reject_bytes(data []u8) {
	decode(data) or {
		assert err.msg().starts_with('VIB:')
		return
	}
	assert false, 'unexpectedly decoded ${data.hex()}'
}

fn test_vib_golden_and_corrupt_bytes() {
	program := vib_program([vib_ins(.undefined), vib_ins(.ret)])
	data := encode(program)!
	// Pin header, fixed-width integers, opcodes, and no padding.
	assert data.hex() == '56494200020000000000000001000000' +
		'000000000000000002000000' +
		'05010000000000000000000000' +
		'1c010000000000000000000000'
	assert decode(data)! == program
	mut legacy := data.clone()
	legacy[4] = 1
	assert decode(legacy)! == program
	for i in 0 .. data.len {
		vib_reject_bytes(data[..i])
	}
	for i in [0, 4, 11, 15, 19, 23, 27, 28, 32, 36, 40, 41, 45, 49, 53] {
		mut bad := data.clone()
		bad[i] = 255
		vib_reject_bytes(bad)
	}
	mut bad := data.clone()
	bad[28] = u8(Op.drop)
	vib_reject_bytes(bad)
	bad = data.clone()
	bad << 0
	vib_reject_bytes(bad)
}

fn test_vib_round_trip_utf8_null_byte_and_closure() {
	first := [vib_arg(.closure, 1), vib_str(.text, '🌿\x00火'), vib_arg(.call, 1), vib_ins(.ret)]
	second := [vib_ins(.enter), vib_str(.lookup, 'x'), vib_ins(.ret)]
	program := Program{
		source:    'path/λ.js'
		functions: [Function{ name: '<main>', code: first },
			Function{ name: 'f', params: ['x'], code: second }]
	}
	data := encode(program)!
	assert encode(decode(data)!)! == data
	assert decode(data)! == program
	mut bad := data.clone()
	bad[12] = 255
	vib_reject_bytes(bad)
}

fn test_vib_operands_and_terminators() {
	ret := vib_ins(.ret)
	value := vib_ins(.yes)
	vib_reject([])
	vib_reject([ret])
	vib_reject([value])
	vib_reject([value, value, ret])
	vib_reject([Instruction{ op: .undefined }, ret])
	vib_reject([vib_arg(.closure, 0), ret])
	vib_reject([vib_arg(.closure, 1), ret])
	vib_reject([vib_arg(.yes, 7), ret])
	vib_reject([vib_str(.yes, 'oops'), ret])
	vib_reject([vib_ins(.lookup), ret])
	vib_reject([vib_arg(.jump, -1), ret])
	vib_reject([value, vib_arg(.jump_false, 3), ret])
	vib_reject([value, ret, vib_arg(.jump, 4), ret])
	vib_reject([value, vib_str(.unary, 'unsupported'), ret])
	vib_reject([value, value, vib_str(.binary, 'unsupported'), ret])
	for spelling in ['.', '1E-', 'e1', '0..2', '33x', ''] {
		vib_reject([vib_str(.number, spelling), ret])
	}
	for spelling in ['.123', '10.', '2.0e+1', '6E-9', '0'] {
		verify(vib_program([vib_str(.number, spelling), ret]))!
	}
}

fn test_vib_flow_branches_loops_and_lexical_merges() {
	ret := vib_ins(.ret)
	value := vib_ins(.yes)
	verify(vib_program([value, vib_arg(.jump_true, 0), value, ret]))!
	verify(vib_program([value, vib_arg(.jump_false, 4), value, vib_arg(.jump, 5), value, ret]))!
	verify(vib_program([value, vib_ins(.raise), ret]))!
	vib_reject([vib_ins(.leave), value, ret])
	vib_reject([vib_ins(.enter), value, ret])
	vib_reject([value, vib_arg(.jump, 0), ret])
	vib_reject([vib_ins(.enter), vib_arg(.jump, 0), ret])
	vib_reject([value, vib_arg(.jump_true, 3), vib_ins(.enter), value, ret])
	vib_reject([value, vib_arg(.jump_false, 3), value, value, ret])
	vib_reject([value, vib_arg(.jump_true, 3), value, ret])
}

fn test_vib_stack_effects_and_bounds() {
	ret := vib_ins(.ret)
	value := vib_ins(.yes)
	verify(vib_program([value, value, vib_ins(.dup2), vib_ins(.swap), vib_ins(.set), vib_ins(.get),
		ret]))!
	for op in [Op.dup2, .swap, .get, .set] {
		vib_reject([value, vib_ins(op), ret])
	}
	for op in [Op.object_new, .array_new, .call] {
		vib_reject([value, vib_arg(op, 2), ret])
		vib_reject([vib_arg(op, max_int), ret])
	}
	vib_reject([vib_str(.text, 'a'.repeat(vib_max_string + 1)), ret])
	mut scopes := []Instruction{len: vib_max_scopes + 1, init: vib_ins(.enter)}
	scopes << value
	scopes << ret
	vib_reject(scopes)
	mut values := []Instruction{len: vib_max_slots + 1, init: value}
	values << vib_arg(.array_new, vib_max_slots)
	values << vib_ins(.drop)
	values << ret
	vib_reject(values)
}

fn vib_v2_only(program Program) ! {
	mut data := encode(program)!
	assert data[4] == 2
	assert decode(data)! == program
	data[4] = 1
	vib_reject_bytes(data)
}

fn test_vib_extensions_require_v2() ! {
	// Opcode bytes are part of the wire format, independent of V enum names.
	ops := [Op.get_method, .call_method, .try_begin, .try_end, .try_finally, .yield_value]
	for i, op in ops {
		assert int(op) == 30 + i
	}
	value := vib_ins(.undefined)
	ret := vib_ins(.ret)
	vib_v2_only(vib_program([value, value, vib_ins(.get_method), vib_ins(.drop), ret]))!
	vib_v2_only(vib_program([value, value, vib_arg(.call_method, 0), ret]))!
	for name in ['#numeric', '#inc', '#dec'] {
		vib_v2_only(vib_program([value, vib_str(.unary, name), ret]))!
	}
	for name in ['in', 'instanceof'] {
		vib_v2_only(vib_program([value, value, vib_str(.binary, name), ret]))!
	}
	for op in [Op.try_begin, .try_finally] {
		vib_v2_only(vib_program([vib_arg(op, 4), vib_ins(.try_end), value, ret, ret]))!
	}
	for marker in ['<gen>:', '<async>:', '<async-gen>:'] {
		nested := Function{ name: marker + 'g', code: [value, vib_ins(.yield_value), ret] }
		vib_v2_only(Program{ functions: [Function{ code: [value, ret] }, nested] })!
	}
	mut legacy := encode(vib_program([value, vib_str(.unary, 'typeof'), ret]))!
	legacy[4] = 1
	assert encode(decode(legacy)!)![4] == 2
}

fn test_vib_handler_and_suspension_validation() ! {
	value := vib_ins(.undefined)
	ret := vib_ins(.ret)
	vib_reject([value, vib_ins(.get_method), ret])
	vib_reject([value, vib_ins(.call_method), ret])
	vib_reject([value, value, vib_arg(.call_method, 1), ret])
	vib_reject([value, ret, vib_arg(.call_method, vib_max_slots - 1), ret])
	vib_reject([value, vib_ins(.yield_value), ret])
	vib_reject([vib_ins(.try_end), value, ret])
	for op in [Op.try_begin, .try_finally] {
		vib_reject([vib_arg(op, 5), vib_ins(.try_end), value, ret, ret])
		vib_reject([value, vib_arg(op, 4), vib_ins(.try_end), ret, ret])
		// The handler target and a normal jump have the same stack height,
		// but the protected range is still active along the jump edge.
		vib_reject([vib_arg(op, 4), value, vib_arg(.jump, 4), vib_ins(.try_end), ret])
		vib_reject([vib_ins(.enter), vib_arg(op, 6), vib_ins(.leave), vib_ins(.try_end), value,
			ret, vib_ins(.raise), ret])
	}
	nested := Function{ name: 'ordinary', code: [value, vib_ins(.yield_value), ret] }
	verify(Program{ functions: [Function{ code: [value, ret] }, nested] }) or {
		assert err.msg().contains('yield outside resumable function')
		return
	}
	assert false, 'yield accepted inside ordinary function'
}

fn test_direct_vib_execution_verifies_before_running() ! {
	program := compile('function plus(n) { return n+1 } console.log(plus(4)); plus(1)', 'verified.js')!
	bytes := encode(program)!
	for fuel in [1, 4, 15, 100] {
		config := Config{ fuel: u64(fuel) }
		assert execute_bytecode(bytes, config)! == execute(decode(bytes)!, config)
	}
	mut data := encode(vib_program([vib_ins(.undefined), vib_ins(.ret)]))!
	// A valid wire encoding whose entry point pops a nonexistent operand.
	data[28] = u8(Op.drop)
	execute_bytecode(data, Config{}) or {
		assert err.msg().contains('stack underflow')
		return
	}
	assert false
}

fn test_open_bytecode_session_isolates_state_and_validates_before_init() ! {
	program := compile('let n=0; function next() { return ++n }', 'counter.js')!
	bytes := encode(program)!
	mut first := open_bytecode_session(bytes, Config{}, Host{})!
	mut second := open_bytecode_session(bytes, Config{}, Host{})!
	mut reference := open_session(decode(bytes)!, Config{}, Host{})!
	assert first.call('next', []) == reference.call('next', [])
	assert first.call('next', []).value.n == 2
	assert second.call('next', []).value.n == 1
	mut data := encode(vib_program([vib_ins(.undefined), vib_ins(.ret)]))!
	data[28] = u8(Op.drop)
	open_bytecode_session(data, Config{}, Host{}) or {
		assert err.msg().contains('stack underflow')
		return
	}
	assert false, 'accepted stack underflow during session load'
}

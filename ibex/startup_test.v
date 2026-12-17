module ibex

import math

fn test_deferred_prototype_identity_and_checkpoints() ! {
	program := compile('
		async function* stream() { yield 1; }
		function asyncParent() { return Object.getPrototypeOf(Object.getPrototypeOf(stream())); }
		function asyncFunctionParent() { return Object.getPrototypeOf(stream).prototype; }
		function arrayParent() { return Object.getPrototypeOf([]); }
		function arrayTable() { return [][Symbol.unscopables]; }
		function bufferParent() { return ArrayBuffer.prototype; }
		function functionParent() { return Object.getPrototypeOf(stream.call); }
		function check() {
			return arrayParent() === Array.prototype &&
				arrayTable() === Array.prototype[Symbol.unscopables] &&
				arrayTable().includes && Object.getPrototypeOf(arrayTable()) === null &&
				bufferParent() === ArrayBuffer.prototype &&
				functionParent() === Function.prototype &&
				asyncParent() === asyncFunctionParent();
		}
	', 'prototypes.js')!
	mut a := open_session(program, Config{}, Host{})!
	mut b := open_session(program, Config{}, Host{})!
	for key in ['#ArrayPrototype', '#ArrayBufferPrototype', '#FunctionPrototype',
		'#AsyncGeneratorFunctionPrototype', '#AsyncGeneratorPrototype'] {
		before := a.vm.root.values[key] or { return error('Missing prototype ' + key) }
		assert voidptr(before.obj) == voidptr(deferred_intrinsic)
	}
	// Trigger each end of the generator alias in a different order.
	left := a.call('asyncParent', []).value
	right := b.call('asyncFunctionParent', []).value
	assert strict_equal(left, a.call('asyncFunctionParent', []).value)
	assert strict_equal(right, b.call('asyncParent', []).value)
	assert !strict_equal(left, right)
	assert a.call('check', []).report.result == 'true'
	snap := b.checkpoint()
	for name in ['arrayParent', 'arrayTable', 'bufferParent', 'asyncFunctionParent'] {
		val := b.call(name, []).value
		assert !isnil(val.obj)
		assert voidptr(val.obj) != voidptr(deferred_intrinsic)
		assert voidptr(val.obj) != voidptr(a.call(name, []).value.obj)
		b.restore(snap)!
		assert strict_equal(val, b.call(name, []).value)
	}
	assert b.call('check', []).report.result == 'true'
}

fn test_deferred_sibling_prototype_does_not_replace_host_overrides() ! {
	program := compile('1', 'host.js')!
	for key in ['#AsyncGeneratorPrototype', '#AsyncGeneratorFunctionPrototype'] {
		custom := object({
			'marker': num(7)
		})
		mut vm := new_machine(program, Config{}, Host{
			globals: {
				key: custom
			}
		})!
		vm.materialize_builtins()
		assert strict_equal(vm.load_intrinsic(key), custom)
	}
}

fn test_small_and_large_parameter_tables_reject_duplicates() ! {
	for count in [2, local_limit, local_limit + 1, vib_max_params] {
		mut names := []string{len: count, init: 'p${index}'}
		names[count - 1] = names[0]
		body := [Instruction{ op: .undefined, line: 1 }, Instruction{ op: .ret, line: 1 }]
		p := Program{ functions: [Function{ code: body }, Function{ params: names, code: body }] }
		verify(p) or {
			assert err.msg().contains('duplicate parameter')
			continue
		}
		assert false, 'accepted duplicate parameter with ${count} parameters'
	}
}

fn startup_literal(s string) Program {
	return Program{
		functions: [Function{
			code: [Instruction{ op: .number, s: s, line: 1 }, Instruction{ op: .result, line: 1 },
				Instruction{ op: .undefined, line: 1 }, Instruction{ op: .ret, line: 1 }]
		}]
	}
}

fn test_integer_preparation_matches_original_number_parser_bit_for_bit() ! {
	for spelling in ['1', '0', '000000000000000', '999999999999999', '1000000000000000',
		'1234567890123456', '9007199254740993', '18446744073709551615', '00000000123', '123.4',
		'.0099', '1e+10', '3e-307', '1e-900', '3e+999'] {
		bytes := encode(startup_literal(spelling))!
		session := open_bytecode_session(bytes, Config{}, Host{})!
		assert session.initial.value.kind == .number
		assert math.f64_bits(session.initial.value.n) == math.f64_bits(spelling.f64()), spelling
	}
	// A negative sign is always a separate opcode. Preserve negative zero.
	for source in ['-0', '-0.0', '-1e-900', '-0x0'] {
		bytes := encode(compile(source, 'negative.js')!)!
		session := open_bytecode_session(bytes, Config{}, Host{})!
		assert math.f64_bits(session.initial.value.n) == (u64(1) << 63)
	}
}

fn test_bad_number_wire_fields_rejected_before_preparation() ! {
	for invalid in ['-0', '+0', '0x1', '1_0', '.', '1e-', '42\x00', '1\t', 'NaN', '1..3'] {
		valid := '1'.repeat(invalid.len)
		mut bytes := encode(startup_literal(valid))!
		// This field ends before the fixed-width result, undefined and ret.
		start := bytes.len - 3 * 13 - valid.len
		for i, b in invalid { bytes[start + i] = b }
		open_bytecode_session(bytes, Config{}, Host{}) or {
			assert err.msg().contains('invalid numeric literal')
			continue
		}
		assert false, 'accepted malformed number ${invalid}'
	}
}

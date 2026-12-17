module ibex

fn test_local_shadowing_and_loop_scope_reuse() ! {
	program := compile('
		function collect(x) {
			let total = 0;
			for (let i = 0; i < 40; i++) {
				let x = i;
				if (x === 1) continue;
				if (x === 4) break;
				{ const x = 10; total += x; }
				total += x;
			}
			x += total;
			return x;
		}
		collect(7);
	', 'shadow.js')!
	report := execute(program, Config{})
	assert report.ok, report.error
	assert report.result == '42'
}

fn test_local_duplicates_and_constant_writes_fail() ! {
	for source, expected in {
		'let x = 1; let x = 2;':                     'Duplicate binding: x'
		'let Math = 1;':                             'Duplicate binding: Math'
		'function f(x) { let x = 0; } f(1);':        'Duplicate binding: x'
		'function f() { const x = 1; x = 2; } f();': 'TypeError: assignment to constant x'
		'const x = 1; function f() { x = 2; } f();': 'TypeError: assignment to constant x'
	} {
		report := execute(compile(source, 'binding.js')!, Config{})
		assert report.exit_code == 1, source
		assert report.error == expected, source
	}
}

fn test_leaf_updates_captured_block_after_parent_returns() ! {
	program := compile('
		function make(x) {
			{ let count = x;
			  return function add(delta) {
				{ let count = 0; count += 100; }
				count += delta;
				return count;
			  };
			}
		}
		const one = make(10);
		const two = make(100);
	', 'capture.js')!
	mut session := open_session(program, Config{}, Host{})!
	assert session.call('one', [num(3)]).report.result == '13'
	assert session.call('two', [num(4)]).report.result == '104'
	assert session.call('one', [num(5)]).report.result == '18'
}

// A parameter counts toward the 16-binding limit just like a declaration.
fn test_bindings_at_and_beyond_local_limit() ! {
	for count in [15, 16, 24] {
		mut declarations := ''
		for i in 1 .. count + 1 {
			declarations += 'let item${i} = ${i};'
		}
		source := 'function f(x) { ${declarations} item${count} += x; return item1 + item${count}; }'
		mut session := open_session(compile(source, 'many.js')!, Config{}, Host{})!
		for n in [3, 5] {
			answer := session.call('f', [num(n)])
			assert answer.report.ok, answer.report.error
			assert answer.value.n == count + n + 1
		}
		assert session.call('f', []).report.result == 'NaN'
	}
}

fn prepared_host_sum(args []Value) !Value {
	mut total := 0.0
	for value in args { total += value.n }
	return num(total)
}

fn test_published_host_alias_and_large_argument_slice() ! {
	p := compile('const add = hostSum; { const hidden = add; }
		add(1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17);', 'alias.js')!
	host := Host{
		functions: {
			'hostSum': prepared_host_sum
		}
	}
	mut session := open_session(p, Config{}, host)!
	assert session.initial.report.result == '153'
	assert session.call('add', [num(40), num(2)]).report.result == '42'
	assert session.call('hidden', []).report.error == 'Unknown function: hidden'
	assert execute_with_host(p, Config{ call: 'add' }, host).report.result == '0'
}

fn test_nested_arrays_own_values_after_stack_growth_and_trimming() ! {
	mut expr := '[0]'
	for i in 1 .. 85 {
		expr = '[${i},${expr}]'
	}
	p := compile('const a = ${expr}; const b = [3,4,5]; a[1][0] += b[0]; a;', 'deep.js')!
	out := execute_with_host(p, Config{}, Host{})
	assert out.report.ok, out.report.error
	mut current := out.value
	for i := 84; i > 0; i-- {
		assert current.kind == .array
		assert current.at(0).n == if i == 83 { 86 } else { i }
		current = current.at(1)
	}
	assert current.at(0).kind == .number
	assert current.at(0).n == 0
}

fn test_preparation_preserves_instruction_costs_lines_and_bytes() ! {
	p := compile('function sum(a) {\n  let b = 3;\n  return a + b;\n}\nsum(4)', 'cost.js')!
	bytes := encode(p)!
	for program in [p, decode(bytes)!] {
		// Five instructions to reach sum, six inside it, three to finish main.
		done := execute(program, Config{ fuel: 14 })
		assert done.ok && done.result == '7' && done.fuel_spent == 14
		stopped := execute(program, Config{ fuel: 9 })
		assert stopped.exit_code == 3 && stopped.fuel_spent == 9
		assert stopped.trace == ['sum (cost.js:3)', '<main> (cost.js:5)']
		assert encode(program)! == bytes
	}
}

fn test_shortcuts_match_checked_dispatch_at_each_fuel_boundary() ! {
	// Enabling the clock forces the individually checked path.
	for src in [
		'let x=0; for(let i=0;i<4;i++){ x = (x * 19 + i) % 37; } x;',
		'function q(o) { let x=o.field; for(let i=3;i>0;i--){x+=i;} return x; } q({field:4})',
		'function f() { const n = 2; n++; } f()',
		'function f(x) { x++; return x; } f("3")',
		'let x=2; for(let i=0;i<2;i++){ x = x * 3; } throw x;',
	] {
		program := compile(src, 'checked.js')!
		full := execute(program, Config{ timeout_ms: 5000 })
		for fuel in 0 .. int(full.fuel_spent) + 2 {
			fast := execute(program, Config{ fuel: u64(fuel) })
			checked := execute(program, Config{ fuel: u64(fuel), timeout_ms: 5000 })
			assert fast == checked, 'fuel=${fuel} source=${src}'
		}
	}
}

fn test_program_edits_do_not_replace_verified_session_instructions() ! {
	mut p := compile('function f(a) { return a + 2; }', 'isolated.js')!
	mut session := open_session(p, Config{}, Host{})!
	p.functions[1].params[0] = 'b'
	p.functions[1].code[0].op = .drop
	assert session.call('f', [num(40)]).report.result == '42'
	assert execute(p, Config{}).exit_code == 2
}

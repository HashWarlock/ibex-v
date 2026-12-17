module ibex

fn host_discount(args []Value) !Value {
	if args.len != 1 || args[0].kind != .number { return error('Expected a price') }
	return num(args[0].n * 0.9)
}

fn test_values_cross_the_host_boundary_without_json() ! {
	script := compile('basket.total = discount(basket.total); basket.lines.push("tea"); basket', 'checkout.ts')!
	lines := array_value([text('coffee')])
	basket := object({
		'total': num(100)
		'lines': lines
	})
	host := Host{
		globals:   {
			'basket': basket
		}
		functions: {
			'discount': host_discount
		}
	}
	got := execute_with_host(script, Config{}, host)
	assert got.report.ok, got.report.error
	assert basket.field('total').n == 90
	assert lines.at(1).s == 'tea'
	assert strict_equal(got.value, basket)
	missing := execute(script, Config{})
	assert !missing.ok
	assert missing.error.contains('basket')
}

fn test_session_checkpoints_preserve_aliases_and_captured_state() ! {
	program := compile('
		function makeCounter() { let x = 0; return () => ++x; }
		const next = makeCounter();
		const ref = state;
		state.loop = state;
		function commit(delta: number) {
			ref.items.push(delta);
			ref.last = next();
			console.log(ref.items.join(","));
			return Math.random() + ref.last;
		}
		function resetThenThrow() { state.items = []; throw "stop"; }
	', 'state.ts')!
	items := array_value([])
	state := object({
		'items': items
	})
	mut session := open_session(program, Config{ seed: 3 }, Host{
		globals: {
			'state': state
		}
	})!
	saved := session.checkpoint()
	first := session.call('commit', [num(7)])
	assert first.report.ok, first.report.error
	assert first.report.logs == ['7']
	assert items.at(0).n == 7
	assert state.field('last').n == 1
	second := session.call('commit', [num(8)])
	assert second.report.logs == ['7,8']
	assert first.report.logs == ['7']
	assert state.field('last').n == 2
	assert !session.call('resetThenThrow', []).report.ok
	session.restore(saved)!
	assert strict_equal(state.field('items'), items)
	assert strict_equal(state.field('loop'), state)
	assert state.field('last').kind == .undefined
	assert items.at(0).kind == .undefined
	replay := session.call('commit', [num(7)])
	assert first.report == replay.report
	session.restore(saved)!
	assert items.at(0).kind == .undefined
	mut other := open_session(compile('0', 'second.ts')!, Config{}, Host{})!
	other.restore(saved) or {
		assert err.msg().contains('different session')
		return
	}
	assert false
}

fn test_limits_and_console_grant() ! {
	fuel := execute(compile('while (true) {}', 'loop.ts')!, Config{ fuel: 100 })
	assert fuel.exit_code == 3
	assert fuel.fuel_spent == 100
	heap := execute(compile('let x="x"; for(let i=0; i<21;i++) x=x+x;', 'heap.ts')!, Config{ max_heap_mb: 1 })
	assert heap.exit_code == 5
	denied := execute(compile('console.log("blocked")', 'log.ts')!, Config{ allow_console: false })
	assert denied.exit_code == 6
	assert denied.logs.len == 0
	overflow := execute(compile('function loop(){loop()} loop()', 'loop.ts')!, Config{})
	assert overflow.exit_code == 1
	assert overflow.error.contains('call depth')
	assert overflow.trace.len == 128
	forbidden := execute(compile('const x=1; x=2;', 'constant.ts')!, Config{})
	assert forbidden.error.contains('constant x')
}

fn test_source_and_loaded_program_match_at_the_same_budget() ! {
	src := '
		function total() {
			const a: number[] = [1, 2, 3, 4, 5];
			a.push(6);
			console.log(Date.now(), Math.random());
			return a.filter(x=>x%2===0).map(x=>x*x).reduce((a,b)=>a+b,0);
		}'
	program := compile(src, 'numbers.ts')!
	loaded := decode(encode(program)!)!
	config := Config{ call: 'total', now_ms: 1234, seed: 42 }
	report := execute(program, config)
	assert report.ok, report.error
	assert report.result == '56'
	assert report.logs[0].starts_with('1234 ')
	assert execute(loaded, config) == report
	assert execute(loaded, Config{ ...config, fuel: report.fuel_spent }).ok
	assert execute(loaded, Config{ ...config, fuel: report.fuel_spent - 1 }).exit_code == 3
	assert execute(loaded, Config{ ...config, seed: 1 }).logs != report.logs
}

fn test_errors_report_the_original_lines() ! {
	program := compile('function fail() {\n throw "oops"\n}\nfail()', 'demo.ts')!
	report := execute(decode(encode(program)!)!, Config{})
	assert !report.ok
	assert report.error == 'Uncaught: oops'
	assert report.trace == ['fail (demo.ts:2)', '<main> (demo.ts:4)']
}

fn test_array_builtins_and_callbacks() ! {
	for script, expected in {
		'const a = [NaN]; a.includes(NaN) && a.indexOf(NaN) === -1': 'true'
		'const x = [1, 2, 3]; x.slice(-2).join("|")':                '2|3'
		'const a = [1,2,3]; a.map(String).join("-")':                '1-2-3'
		'let total = 0; [2,3].forEach(x=>total+=x); total':          '5'
		'const x={name:"Ada"}; Object.keys(x).join(",")':            'name'
	} {
		report := execute(compile(script, 'array.ts')!, Config{})
		assert report.ok, report.error
		assert report.result == expected, script
	}
	assert !execute(compile('[].map(0)', 'array.ts')!, Config{}).ok
}

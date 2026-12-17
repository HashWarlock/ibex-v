module ibex

fn test_leaf_reuse_is_observationally_equal_and_pays_all_budgets() ! {
	program := compile('
		const data=[{n:3},{n:5}];
		function read(){
			let sum=0;
			for(let i=0;i<data.length;i++){sum+=data[i].n}
			return sum;
		}
		function write(v){data[1].n=v}
		function change(){data.push({n:4})}
		function getData(){return data}
	', 'reuse.js')!
	mut fast := open_session(program, Config{}, Host{})!
	mut normal := open_session(program, Config{ disable_memo: true }, Host{})!
	for _ in 0 .. 5 {
		assert fast.call('read', []).report == normal.call('read', []).report
		assert fast.vm.remaining == normal.vm.remaining
		assert !isnil(fast.vm.leaf.callee)
		assert isnil(normal.vm.leaf.callee)
	}
	before := fast.checkpoint()
	fast.call('write', [num(10)])
	assert fast.call('read', []).value.n == 13
	fast.call('change', [])
	assert fast.call('read', []).value.n == 17
	fast.restore(before)!
	assert fast.call('read', []).value.n == 8
	fast.call('getData', [])
	assert !fast.vm.can_reuse
	assert fast.call('read', []).value.n == 8
	assert isnil(fast.vm.leaf.callee)
	fast.restore(before)!
	normal.vm.remaining = 370
	fast.vm.remaining = 370
	assert fast.call('read', []).report == normal.call('read', []).report
}

fn test_leaf_guards_for_effects_scopes_and_aliases() ! {
	for source in [
		'let x=0;function f(){return ++x}',
		'let x=0; const a={get x(){return ++x}}; function f(){return a.x}',
		'let x=0;const a={valueOf(){return ++x}};function f(){return +a}',
		'let x=0;const a=new Proxy({}, {get(){return ++x}});function f(){return a.k}',
		'function make(){let x=0;return ()=>++x} const f=make()',
		'const a={k:0};function f(){return ++a.k}',
	] {
		mut session := open_session(compile(source, 'change.js')!, Config{}, Host{})!
		for n in 1 .. 5 {
			assert session.call('f', []).value.n == n, source
		}
		assert isnil(session.vm.leaf.callee)
	}
	mut session := open_session(compile('function f(){return a.n}', 'host.js')!, Config{}, Host{
		globals: {
			'a': object({
				'n': num(2)
			})
		}
	})!
	assert session.call('f', []).value.n == 2
	assert isnil(session.vm.leaf.callee)
}

fn test_math_callbacks_preserve_getters_errors_and_all_fuel_exits() ! {
	program := compile('let hits=0;const a=[{x:2,y:4},{get x(){hits++;return 7},y:3}];
		const out=a.map(i=>i.x*i.y).reduce((x,y)=>x+y,0); [out,hits].join(",")', 'math.js')!
	full := execute(program, Config{})
	assert full.result == '29,1'
	for limit in 0 .. int(full.fuel_spent) + 2 {
		assert execute(program, Config{ fuel: u64(limit) }) == execute(program, Config{ fuel: u64(limit), timeout_ms: 5000 })
	}
}

fn test_memo_and_small_scopes_preserve_budget_boundaries() ! {
	program := compile('const a=[1,2,3];function read(){let n=0;for(let i=0;i<a.length;i++)n+=a[i];return n}let s=0;for(let j=0;j<4;j++){s+=read()}s', 'mix.js')!
	for limit in 0 .. 720 {
		assert execute(program, Config{ fuel: u64(limit) }) == execute(program, Config{ fuel: u64(limit), disable_memo: true })
	}
}

fn test_dense_math_falls_back_without_partial_updates() ! {
	for src in [
		'const a=[1,2,3];a.map((x,i)=>x+i).reduceRight((x,y)=>x-y, 20)',
		'const a=[1,2,"z"];a.map((x,i)=>x+i).reduce((x,y)=>x+y, 0)',
		'let hits=0;const a=[{v:2},{get v(){hits++;return 3}}];a.map(x=>x.v*3).join(":")+":"+hits',
		'let a=[1,,3];a.map((x,i)=>x+i).join(":")',
	] {
		p := compile(src, 'dense.js')!
		full := execute(p, Config{})
		assert full.ok, full.error
		for fuel in 0 .. int(full.fuel_spent) + 2 {
			compare_math_reports(p, Config{ fuel: u64(fuel) }, 100000)!
		}
		for limit := 200; limit < 6000; limit += 97 {
			compare_math_reports(p, Config{}, limit)!
		}
	}
}

fn compare_math_reports(p Program, c Config, budget int) ! {
	mut normal := new_machine(p, Config{ ...c, timeout_ms: 5000 }, Host{})!
	mut fast := new_machine(p, c, Host{})!
	normal.remaining = budget
	fast.remaining = budget
	assert fast.run(true, '', []).report == normal.run(true, '', []).report
	assert fast.remaining == normal.remaining
}

fn test_report_replaces_unpaired_surrogate_once() ! {
	out := execute_with_host(compile(r'"a\uD800b"', 'surrogate.js')!, Config{}, Host{})
	assert out.report.result == 'a�b'
	assert wtf8_surrogate_at(out.value.s, 1) == 0xd800
}

fn test_timed_session_leaf_checks_deadline_before_replay() ! {
	prog := compile('const v={x:1};function f(){return v.x+3}function set(){v.x=7}', 'timed.js')!
	mut s := open_session(prog, Config{ timeout_ms: 1000 }, Host{})!
	first := s.call('f', [])
	assert first.report.ok
	assert !isnil(s.vm.leaf.callee)
	cost := s.vm.leaf.bytes
	before := s.vm.remaining
	second := s.call('f', [])
	assert first.report == second.report
	assert s.vm.remaining == before - cost
	// Simulate a deadline that expired between run() and dispatch.
	s.vm.started = 0
	s.vm.spent = 0
	target := s.vm.root.values['f'] or { return error('No f') }
	s.vm.apply(target, []) or {
		assert err.msg() == 'Execution timed out'
		assert s.vm.remaining == before - cost
		assert s.vm.spent == 0
		s.call('set', [])
		assert s.call('f', []).value.n == 10
		return
	}
	assert false
}

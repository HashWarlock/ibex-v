module ibex

fn test_scratch_frame_isolation_recursion_failure_and_recovery() ! {
	p := compile('function sum(n) {
		const before = n;
		if (n < 0) throw new Error("negative");
		if (n === 0) return 0;
		const inner = sum(n-1);
		return inner + before;
	}', 'sum.js')!
	mut session := open_session(p, Config{}, Host{})!
	mut alias := session
	assert session.call('sum', [num(7)]).value.n == 28
	assert !alias.call('sum', [num(-1)]).report.ok
	assert !session.vm.scratch.busy
	assert session.vm.scratch.locals.len == 0
	assert session.call('sum', [num(3)]).value.n == 6
	assert alias.call('sum', [num(2)]).value.n == 3
}

fn test_numeric_length_branch_and_math_fuel_boundaries() ! {
	p := compile('const xs = [1.5, -2.5, 3.3];
		function sum() {
			let total = 0;
			for (let i=0; i<xs.length; i++) total += Math.round(xs[i]);
			return total;
		}', 'round.js')!
	cfg := Config{ call: 'sum' }
	ref := execute(p, cfg)
	assert ref.ok
	assert ref.result == '3'
	for fuel in u64(0) .. ref.fuel_spent + 1 {
		mut fast := new_machine(p, Config{ ...cfg, fuel: fuel }, Host{})!
		mut slow := new_machine(p, Config{ ...cfg, fuel: fuel, timeout_ms: 5000 }, Host{})!
		assert fast.run(true, cfg.call, []).report == slow.run(true, cfg.call, []).report
		assert fast.remaining == slow.remaining
		assert !fast.scratch.busy
	}
}

fn test_numeric_length_comparison_guards_and_shadowed_method() ! {
	p := compile('const xs = [1,2]; const m = {round: n => n+10};
		function get(i) { if (i < xs.length) return m.round(i); return -1; }
		get(0/0) + get(1) + get(2)', 'branch.js')!
	assert execute(p, Config{}).result == '9'
	assert execute(p, Config{}) == execute(p, Config{ timeout_ms: 5000 })
}

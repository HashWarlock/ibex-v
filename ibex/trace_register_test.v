module ibex

fn test_trace_checks_private_registers_before_direct_access() {
	n := trace_registers
	regs := []f64{len: n}
	for step in [
		TraceStep{ op: .add, a: -1, dst: 2 },
		TraceStep{ op: .sub, b: n, dst: 2 },
		TraceStep{ op: .mul, dst: 0 },
		TraceStep{ op: .div, dst: n },
		TraceStep{ op: .round, dst: -1 },
		TraceStep{ op: .index, a: n, dst: 3 },
	] {
		b := TraceBuilder{ regs: regs, code: [step] }
		assert !b.registers_valid(1, 2)
	}
	valid := TraceBuilder{ regs: regs, code: [TraceStep{ op: .index, a: n - 1, dst: 999 }] }
	assert valid.registers_valid(1, n - 1)
	assert !valid.registers_valid(1, n)
	assert !valid.registers_valid(n + 1, 0)
}

fn test_trace_uses_final_register_and_falls_back_beyond_limit() ! {
	// One input, two registers per addition, one result for Math.round.
	for additions in [63, 64] {
		source := 'function f(x) { return Math.round(x' + '+1'.repeat(additions) + ') }'
		prog := compile(source, 'capacity.js')!
		mut fast := open_session(prog, Config{ disable_memo: true }, Host{})!
		mut slow := open_session(prog, Config{ disable_memo: true, timeout_ms: 5000 }, Host{})!
		for i in 0 .. 16 {
			args := [num(i - 3.25)]
			assert fast.call('f', args) == slow.call('f', args)
			assert fast.vm.remaining == slow.vm.remaining
		}
		if additions == 63 {
			assert !isnil(fast.bank)
			assert fast.bank.paths[0].result == trace_registers - 1
		} else {
			assert isnil(fast.bank)
		}
	}
}

fn test_trace_keeps_array_index_guards_wider_than_registers() ! {
	prog := compile('const a=[]; for(let i=0;i<301;i++)a.push({x:i}); function f(i){return a[i].x+1}', 'wide.js')!
	mut s := open_session(prog, Config{ disable_memo: true }, Host{})!
	for _ in 0 .. 12 {
		assert s.call('f', [num(300)]).value.n == 301
		assert s.call('f', [num(44)]).value.n == 45
	}
	assert !isnil(s.bank) && s.bank.paths.len == 2
}

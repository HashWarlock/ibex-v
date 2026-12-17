module ibex

// Setting the clock forces ordinary, instruction-by-instruction dispatch.
// Compare the full report (including fuel, logs, error and source location)
// as well as the allocation budget retained by a persistent machine.
fn compare_numeric_dispatch(program Program, cfg Config, budget i64) !Report {
	mut fast := new_machine(program, cfg, Host{})!
	mut checked := new_machine(program, Config{ ...cfg, timeout_ms: 5000 }, Host{})!
	if budget >= 0 {
		fast.remaining = budget
		checked.remaining = budget
	}
	got := fast.run(true, cfg.call, []).report
	want := checked.run(true, cfg.call, []).report
	assert got == want, 'fuel=${cfg.fuel} budget=${budget} got=${got} checked=${want}'
	assert fast.remaining == checked.remaining, 'fuel=${cfg.fuel} budget=${budget}'
	return got
}

fn numeric_plan_count(p Program) !int {
	vm := new_machine(p, Config{}, Host{})!
	mut count := 0
	for plan in vm.plans {
		for op in plan.operands {
			if !isnil(op.loop) { count++ }
		}
	}
	return count
}

const numeric_loop_source = 'let sum=1;
	for (let i=0; i<4; i++) {
		sum = sum * 2 + i;
	}'

// Test a real compiler-produced trace directly. Parity tests alone could be
// green if the recognizer or a slot guard disabled every optimized iteration.
fn test_numeric_loop_executes_and_stops_before_partial_iterations() ! {
	p := decode(encode(compile(numeric_loop_source, 'iterations.js')!)!)!
	assert numeric_plan_count(p)! == 1
	vm := new_machine(p, Config{}, Host{})!
	mut sum_id := 0
	for op in vm.plans[0].operands {
		if op.ins.op == .bind && op.ins.s == 'sum' { sum_id = op.name_id }
		if isnil(op.loop) { continue }
		trace := op.loop
		assert trace.counter == trace.rebind && trace.rebind != 0 && trace.result
		assert sum_id != 0 && trace.instructions > 0 && trace.bytes == 128 + 224 + 'i'.len
		for n, expected in [1, 2, 5, 12, 27] {
			for by_heap in [false, true] {
				mut locals := Locals{}
				locals.bind(sum_id, 'sum', false, num(1))
				locals.depth++
				locals.bind(trace.counter, 'i', false, num(0))
				mut completion := text('before')
				fuel := trace.instructions * u64(if by_heap { 8 } else { n + 1 }) - 1
				bytes := trace.bytes * (if by_heap { n + 1 } else { 8 }) - 1
				mut machine := new_machine(p, Config{ fuel: fuel }, Host{})!
				machine.remaining = bytes
				machine.run_numeric_loop(trace, mut locals, mut completion)
				assert machine.spent == u64(n) * trace.instructions
				assert machine.remaining == bytes - n * trace.bytes
				assert locals.items[locals.heads[trace.counter]].value.n == n
				assert locals.items[locals.heads[sum_id]].value.n == expected
				assert locals.depth == 1 && locals.len == 2
				if n == 0 {
					assert completion.s == 'before'
				} else {
					assert completion.kind == .number && completion.n == expected
				}
			}
		}
	}
}

fn test_numeric_loop_fuel_and_heap_side_exits() ! {
	p := compile(numeric_loop_source, 'side-exit.js')!
	full := compare_numeric_dispatch(p, Config{}, -1)!
	assert full.ok && full.result == '27'
	for fuel in 0 .. int(full.fuel_spent) + 2 {
		report := compare_numeric_dispatch(p, Config{ fuel: u64(fuel) }, -1)!
		if fuel < full.fuel_spent {
			assert report.exit_code == 3 && report.fuel_spent == fuel
		}
	}
	// Initial bindings, block entry, and per-iteration leave/enter/bind
	// each have separate failure points. Exercise both sides of each charge.
	prefix := i64(96 + 'sum'.len + 128 + 96 + 'i'.len)
	stride := i64(128 + 128 + 96 + 'i'.len)
	for n in 0 .. 4 {
		for cost in [128, 256, int(stride)] {
			for delta in [-1, 0, 1] {
				budget := prefix + n * stride + cost + delta
				report := compare_numeric_dispatch(p, Config{}, budget)!
				if budget < prefix + 4 * stride {
					assert report.exit_code == 5
				}
			}
		}
	}
	heap := compile('let s=0; for(let i=0;i<100000;i++){s+=i;} s', 'heap.js')!
	assert compare_numeric_dispatch(heap, Config{ max_heap_mb: 1 }, -1)!.exit_code == 5
	// Adding one to 2^53 rounds back to the same Number. A zero-allocation
	// loop must still terminate precisely at the fuel limit.
	stalled := compile('let i=9007199254740992;while(i<9007199254740994) i=i+1;', 'fuel.js')!
	assert numeric_plan_count(stalled)! == 1
	exhausted := compare_numeric_dispatch(stalled, Config{ fuel: 4001 }, -1)!
	assert exhausted.exit_code == 3 && exhausted.fuel_spent == 4001
}

fn test_numeric_loop_dynamic_bounds_arithmetic_and_completion() ! {
	for src, expected in {
		'let i=0;let n=7;while(i<n){i=i+1;n=n-1;}':                         '3'
		'let s=0;for(let i=4;i>=1;i--){s=s*10+i;} s':                       '4321'
		'let s=0;for(let i=0;i<=3;i++){s=s+i;} s':                          '6'
		'let s=1;for(let i=4;i>0;i--){s=s*i%17;} s':                        '7'
		'let i=4;let s=-4;while(i>0){s=s%2;i=i-1;} 1/s;':                   '-Infinity'
		'let i=0;while(i<3) i=i+0.5;':                                      '3'
		'let i=0/0;42;while(i<3) i=i+1;':                                   '42'
		'function f(i,n,s){while(i<n){s=s*2+i;i=i+1;}return s;} f(0,4,1);': '27'
		'let i=8;let n=0;for(let i=0;i<3;i++){n=n+i;} i+n;':                '11'
	} {
		p := compile(src, 'numbers.js')!
		assert numeric_plan_count(p)! == 1, src
		report := compare_numeric_dispatch(p, Config{}, -1)!
		assert report.ok && report.result == expected, src + ' ' + report.str()
	}
}

fn test_numeric_loop_guards_keep_generic_semantics() ! {
	for src in [
		'let s="";for(let i=0;i<4;i++){s=s+i;}s',
		'let s="1";for(let i=0;i<4;i++){s=s*2+i;}s',
		'const x=3;for(let i=0;i<2;i++){x=x+i;}',
		'let s=1;let n="4";for(let i=0;i<n;i++){s=s+i;}s',
		'let i=0n;while(i<4)i=i+1;',
		'function f(i,n){while(i<n){i=i+1;}return i;} f(0,undefined)',
	] {
		p := compile(src, 'guard.js')!
		assert numeric_plan_count(p)! == 1, src
		compare_numeric_dispatch(p, Config{}, -1)!
	}
	for src in [
		'let s=0;for(let i=0;i<4;i++){if(i===2)continue;s+=i;}s',
		'let s=0;for(let i=0;i<4;i++){s+=Math.abs(i);}s',
		'let f;for(let i=0;i<3;i++){f=()=>i;} f()',
		'let s=0;for(let i=0,j=4;i<4;i++,j--){s+=j;}s',
		'let i=0;while(i<1)i=' + '1+('.repeat(48) + '1' + ')'.repeat(48) + ';',
	] {
		p := compile(src, 'fallback.js')!
		assert numeric_plan_count(p)! == 0, src
		assert compare_numeric_dispatch(p, Config{}, -1)!.ok, src
	}
}

fn test_numeric_loop_reuses_only_known_pure_calls_and_charges_for_them() ! {
	p := compile('const row={n:3};function price(){return row.n+1}let total=1;
		for(let i=0;i<7;i++)total+=price();total', 'leaf-loop.js')!
	vm := new_machine(p, Config{}, Host{})!
	assert vm.plans[0].operands.any(!isnil(it.loop) && it.loop.leaf_id > 0)
	report := compare_numeric_dispatch(p, Config{}, -1)!
	assert report.result == '29'
	for fuel in 0 .. int(report.fuel_spent) + 1 {
		compare_numeric_dispatch(p, Config{ fuel: u64(fuel) }, -1)!
	}
	for budget := 0; budget < 8000; budget += 37 { compare_numeric_dispatch(p, Config{}, budget)! }
	for src in [
		'let x=0;function next(){return x++}let sum=0;for(let i=0;i<9;i++){sum+=next()}sum',
		'function f(){return 1}let sum=0; for(let i=0;i<10;i++)sum+=f(); f=()=>3; for(let i=0;i<10;i++)sum+=f();sum',
		'function f(){return 1}const t=2;for(let i=0;i<3;i++){t+=f()}',
		'let t=1;function f(){return t}for(let i=0;i<7;i++)t+=f();t',
	] {
		compare_numeric_dispatch(compile(src, 'effects.js')!, Config{}, -1)!
	}
}

// Cover the register allocator directly. An alias of a local must remain a
// snapshot if a nested assignment or the loop update writes that local.
fn test_numeric_loop_snapshot_aliases_and_completion() ! {
	for source in [
		'let x=1;for(let i=0;i<5;i++){ x=x+(x=x+1) }',
		'let x=1;for(let i=0;i<5;i++){ x=x+(x+(x=x+1)) }',
		'let x=1;let y=0;for(let i=0;i<5;i++){ y=(x=x+i)+(x=x+2) } x+y',
		'let x=1;for(let i=0;i<5;i++){ x=(x=(x=i)+i)+i }',
		'let x=2;for(let i=0;i<5;i++){ x=x }',
		'for(let i=0;i<21;i++){ i }',
		'for(let i=0;i<21;i++){ 9 }',
		'for(let i=0;i<21;i++){ i*3 }',
		'let x=0;for(let i=0;i<21;x=x+2){i=i+1;x}',
		'let x=0;for(let i=0;i<21;i++){x=i+1;i;}',
	] {
		p := compile(source, 'snapshot.js')!
		assert numeric_plan_count(p)! == 1, source
		assert compare_numeric_dispatch(p, Config{}, -1)!.ok, source
	}
}

fn test_numeric_remainder_proof_and_budget_boundaries() ! {
	source := 'let x=2; for(let i=0;i<23;i++){x=(x*17+i)%97;}'
	p := decode(encode(compile(source, 'mod.js')!)!)!
	vm := new_machine(p, Config{}, Host{})!
	assert numeric_plan_count(p)! == 1
	for op in vm.plans[0].operands {
		if isnil(op.loop) { continue }
		trace := op.loop
		assert trace.steps.map(it.op) == [MathAction.mul, .add, .rem_lit, .inc]
		assert trace.output != 0 && trace.output != trace.counter
		mut r := [numeric_regs]f64{}
		r[trace.output] = 2
		r[numeric_limit] = trace.bound
		for i, k in trace.literals { r[numeric_literals + i] = k }
		n := unsigned_iterations(trace, mut r, numeric_limit, 18) or {
			return error('expected proven unsigned loop')
		}
		assert n == 18
		mut expected := 2
		for i in 0 .. 18 { expected = (expected * 17 + i) % 97 }
		assert r[trace.output] == expected && r[trace.counter] == 18
		// A dividend larger than a u32 after multiplication must fall back
		// before any state is committed.
		r[trace.output] = 4294967295.0
		if _ := unsigned_iterations(trace, mut r, numeric_limit, 18) {
			assert false
		}
		assert r[trace.output] == 4294967295.0 && r[trace.counter] == 18
		for nsteps in [15, 16, 17, 22, 23] {
			for delta in [-1, 0, 1] {
				fuel := u64(5 + nsteps * int(trace.instructions) + delta)
				compare_numeric_dispatch(p, Config{ fuel: fuel }, -1)!
				bytes := 97 + 128 + 97 + nsteps * trace.bytes + delta
				compare_numeric_dispatch(p, Config{}, bytes)!
			}
		}
	}
}

fn test_numeric_remainder_float_and_overflow_fallbacks() ! {
	for source in [
		'let x=-0;for(let i=0;i<23;i++){x=x%7;}1/x',
		'let x=-14;for(let i=0;i<23;i++){x=x%7;}1/x',
		'let x=-14.125;for(let i=0;i<23;i++){x=(x*1.5+i)%7;}x',
		'let x=3;for(let i=0;i<23;i++){x=x%0;}x',
		'let x=3;for(let i=0;i<23;i++){x=(x+i)%1.5;}x',
		'let x=3;for(let i=0;i<23;i++){x=(x+i)%4294967296;}x',
		'let x=4294967295;for(let i=0;i<23;i++){x=(x*17+i)%97;}x',
		'let x=1;for(let i=0;i<23;i++){x=(x*4294967295+i)%31;}x',
		'let x=1;for(let i=0;i<23;i++){x=(x*2+i)%4294967295;}x',
		'let x=0;for(let i=4294967291;i<4294967295;i++){x=i%7;}x',
		'let x=0;for(let i=0;i<23;i++){i=i+1; x=i%5;}x',
		'let n=23;for(let i=0;i<n;i++){n=n-1;i%4}',
		'let x=1/0;for(let i=0;i<23;i++){x=x%5;}x',
		'let x=0/0;for(let i=0;i<23;i++){x=x%5;}x',
	] {
		p := compile(source, 'unsigned.js')!
		assert numeric_plan_count(p)! == 1, source
		assert compare_numeric_dispatch(p, Config{}, -1)!.ok, source
	}
}

module ibex

import os

fn compare_reduction(program Program, fuel u64, budget i64) ! {
	mut fast := new_machine(program, Config{ fuel: fuel }, Host{})!
	mut plain := new_machine(program, Config{ fuel: fuel, disable_memo: true, timeout_ms: 5000 }, Host{})!
	fast.remaining = budget
	plain.remaining = budget
	a := fast.run(true, '', [])
	b := plain.run(true, '', [])
	assert a.report == b.report
	assert fast.remaining == plain.remaining
}

fn test_reduction_uses_exact_costs_at_all_side_exits() ! {
	src := os.read_file(os.join_path(@VMODROOT, 'bench', 'workloads', 'json.js'))!.replace('i < 200', 'i < 6')
	program := compile(src, 'reduction.js')!
	mut vm := new_machine(program, Config{}, Host{})!
	assert vm.plans[0].operands.any(!isnil(it.reduction))
	before := vm.remaining
	out := vm.run(true, '', [])
	assert out.report.ok
	assert out.report.logs == ['1290']
	budget := before - vm.remaining
	for f in u64(1) .. out.report.fuel_spent + 2 {
		compare_reduction(program, f, before)!
	}
	for b := i64(5); b <= budget; b += 49 { compare_reduction(program, 100000, b)! }
	compare_reduction(program, 100000, budget)!
	compare_reduction(program, 100000, budget - 1)!
}

fn test_reduction_guards_and_rounding() ! {
	for src in [
		'let n=0; for(let i=0;i<20;i++){ const x=0.1; n+=x; } console.log(n)',
		'let s=2; for(let i=0;i<20;i++){ const x=s*2; s+=x; } console.log(s)',
		'let n=0; for(let i=0;i<20;i++){ const x=i+1; n+=x; } console.log(n)',
		'let n=0; for(let i=0;i<20;i++){ const x=0.25; n-=x; } console.log(n)',
		'let n=0,k=0; const a={get v(){return ++k}}; for(let i=0;i<20;i++){const x=a.v; n+=x}console.log(n,k)',
		'let n=0,k=0; const a=[1]; a.map=f=>++k; for(let i=0;i<20;i++){const x=a.map(a=>a+1); n+=x}console.log(n,k)',
		'let n=0,k=0; JSON.parse=x=>++k; for(let i=0;i<20;i++){const x=JSON.parse("1"); n+=x}console.log(n,k)',
		'let n=""; for(let i=0;i<20;i++){const x=1; n+=x}console.log(n)',
		'let n=0; for(let i=0;i<20;i++){const x=[i,2]; n+=x[0]}console.log(n)',
		'let n=0; for(let i=0;i<6;i++){const x=[2,3].map(x=>x+1); n+=x.reduce((a,b)=>a+b,0)} console.log(n)',
		'let n=0; for(let i=0;i<6;i++){const x=1; n+=0.1*x} n',
	] {
		program := compile(src, 'reduction.js')!
		for f in [1, 35, 100, 500, 100000] {
			compare_reduction(program, u64(f), 1000000)!
		}
	}
}

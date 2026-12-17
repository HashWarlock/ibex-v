module ibex

fn test_array_call_preserves_every_fuel_and_allocation_boundary() ! {
	for source in [
		'const a=[{a:9,b:2},{a:12,b:5}];a.map(x=>x.a*x.b).reduce((v,n)=>v+n,7)',
		'[2,4,8].map((x,i)=>x+i,12).reduceRight((v,n)=>v-n)',
		'[9,5,3].reduce((v,n,i)=>v-i)',
		'[4].reduce((x,y)=>x+y)',
		'const xs=[2,3];xs.map(x=>x+1).reduce((v,n,i)=>n*i,3)',
		'let hits=0;const a=[{v:4},{get v(){hits++;return 5}}];a.map(x=>x.v*2).join(",")+":"+hits',
	] {
		p := compile(source, 'inline.js')!
		full := execute(p, Config{})
		assert full.ok, full.error
		for fuel in 0 .. int(full.fuel_spent) + 2 {
			check_array_budgets(p, u64(fuel), 100000)!
		}
		for remaining := 128; remaining <= 3500; remaining += 59 {
			check_array_budgets(p, 100000, remaining)!
		}
	}
}

fn check_array_budgets(p Program, fuel u64, remaining int) ! {
	mut fast := new_machine(p, Config{ fuel: fuel }, Host{})!
	mut normal := new_machine(p, Config{ fuel: fuel, timeout_ms: 5000 }, Host{})!
	fast.remaining = remaining
	normal.remaining = remaining
	assert fast.run(true, '', []).report == normal.run(true, '', []).report
	assert fast.remaining == normal.remaining
}

fn test_array_callback_can_escape_only_through_regular_dispatch() ! {
	for source, expected in {
		'let seen=[];const a=[2];a.map=fn=>seen.push(fn);for(let i=0;i<2;i++)a.map(x=>x*2);[seen[0]===seen[1],seen[0](3),seen[1](5)].join(",")': 'false,6,10'
		'const a=[1,2]; const b=a.map(x=>x+1); const c=a.map(x=>x+1); b[0]=10; [a[0],b[0],c[0],b===c].join(",")':                                '1,10,2,false'
		'let hits=0;const p=new Proxy({n:7},{get(t,k){hits++;return t[k]}}); [p].map(v=>v.n*2)[0]+hits':                                         '15'
		'let count=0;const a=[1,2,3];a.reduce((s,n)=>s+n,++count)+count':                                                                        '8'
		'const a=[1,,3]; const m=a.map((x,i)=>x+i); [m[0],m[2],1 in m].join(",")':                                                               '1,5,false'
		'const a=[1,2,3];a.map((x,i,v)=>x+v.length).join(",")':                                                                                  '4,5,6'
		'const a=[{x:2},{x:3}];a.map(o=>o.x+1).reduceRight((x,y)=>x-y,10)':                                                                      '3'
		'const a=[1,2];a.map(x=>x+"!").join(",")':                                                                                               '1!,2!'
	} {
		report := execute(compile(source, 'escape.js')!, Config{})
		assert report.ok, report.error
		assert report.result == expected, source
	}
}

fn test_dense_and_sparse_indices_precede_inherited_values() ! {
	for source, expected in {
		'let a=[,2]; Object.setPrototypeOf(a,{"0":22,"1":99}); [a[0],a["0"],a[1],a["1"]].join(",")':                                                                             '22,22,2,2'
		'let a=[undefined,2]; Object.setPrototypeOf(a,{"0":22}); [a[0]===undefined,a["0"]===undefined].join(",")':                                                               'true,true'
		'let a=[1,2]; Object.setPrototypeOf(a,{"0":9});delete a[0]; [a[0],a["0"]].join(",")':                                                                                    '9,9'
		'let a=[,2]; let hits=0; const proto={};Object.defineProperty(proto,"0",{get(){hits++;return this[1]+3}});Object.setPrototypeOf(a,proto); [a[0],a["0"],hits].join(",")': '5,5,2'
		'const a=[]; a[41000]=7; Object.setPrototypeOf(a,{"41000":9,"41001":5}); [a[41000],a["41000"],a[41001],a["41001"]].join(",")':                                           '7,7,5,5'
		'const a=[2]; a["00"]=11; a["1x"]=55; [a[0],a["0"],a["00"],a["1x"]].join(",")':                                                                                          '2,2,11,55'
	} {
		report := execute(compile(source, 'indexed.js')!, Config{})
		assert report.ok, report.error
		assert report.result == expected, source
	}
}

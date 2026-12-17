module ibex

fn test_scalar_record_call_charges_match_full_dispatch() ! {
	program := compile('
		JSON.stringify({a:5,b:"x"});
		const value=JSON.stringify({a:5,b:"x"});
		value;
	', 'scalar.js')!
	report := execute(program, Config{})
	assert report.ok, report.error
	assert report.result == '{"a":5,"b":"x"}'
	for fuel in 0 .. int(report.fuel_spent) + 2 {
		check_scalar_record_limits(program, u64(fuel), 100000)!
	}
	for limit := 100; limit < 1700; limit += 7 {
		check_scalar_record_limits(program, 100000, limit)!
	}
}

fn check_scalar_record_limits(program Program, fuel u64, limit int) ! {
	mut fast := new_machine(program, Config{ fuel: fuel }, Host{})!
	mut normal := new_machine(program, Config{ fuel: fuel, disable_memo: true, timeout_ms: 5000 }, Host{})!
	fast.remaining = limit
	normal.remaining = limit
	assert fast.run(true, '', []).report == normal.run(true, '', []).report
	assert fast.remaining == normal.remaining
}

fn test_scalar_record_inline_guards() ! {
	for source, expected in {
		'JSON.stringify({a:1});JSON.stringify=o=>o.a+1; JSON.stringify({a:1})': '2'
		'JSON.stringify({a:1}); JSON.stringify({a:1},(k,v)=>k==="a"?2:v)':      '{"a":2}'
		'JSON.stringify({a:1}); JSON.stringify({a:1,toJSON(){return 7}})':      '7'
		'JSON.stringify({a:1}); JSON.stringify({a:1,a:3})':                     '{"a":3}'
		'JSON.stringify({a:1,b:2}); JSON.stringify({b:2,a:1})':                 '{"b":2,"a":1}'
		'JSON.stringify({a:1}); JSON.stringify({a:2})':                         '{"a":2}'
		'JSON.stringify({a:1}); JSON.stringify({a:1}).length':                  '7'
	} {
		program := compile(source, 'scalar.js')!
		actual := execute(program, Config{})
		assert actual.ok, actual.error
		assert actual.result == expected, source
		assert actual == execute(program, Config{ disable_memo: true })
	}
}

fn test_json_leaf_mutations_are_isolated_across_parses() ! {
	program := compile(r'
		const line = "[{\"x\":1,\"y\":2}]";
		JSON.parse(line); JSON.parse(line);
		const saved = JSON.parse(line)[0];
		const a = JSON.parse(line)[0];
		const b = JSON.parse(line)[0];
		const c = JSON.parse(line)[0];
		const d = JSON.parse(line)[0];
		const e = JSON.parse(line)[0];
		const f = JSON.parse(line)[0];
		const g = JSON.parse(line)[0];
		const h = JSON.parse(line)[0];
		a.x += 1;
		b.extra = 4;
		delete c.x;
		Object.defineProperty(d,"x",{get(){return 17}});
		Object.assign(e,{y:6,z:9});
		Reflect.set(f,"y",13);
		const proxy = new Proxy(g,{});
		proxy.x = 15;
		const token = Symbol("token");
		h[token] = 5;
		Object.setPrototypeOf(h,{z:21});
		Object.freeze(h);
		const next = JSON.parse(line)[0];
		[saved===next,a.x,b.extra,c.x,d.x,e.y,e.z,f.y,g.x,h[token],h.z,
		 Object.isFrozen(next), saved[token],saved.z,JSON.stringify(saved),JSON.stringify(next)].join("|");
	', 'copy.js')!
	cached := execute(program, Config{})
	assert cached.ok, cached.error
	assert cached.result == 'false|2|4||17|6|9|13|15|5|21|false|||{"x":1,"y":2}|{"x":1,"y":2}'
	assert cached == execute(program, Config{ disable_memo: true })
}

fn test_cached_scalar_leaf_checkpoint_and_cross_session_writes() ! {
	p := compile(r'
		const source = "{\"x\":2}";
		JSON.parse(source); JSON.parse(source);
		const a = JSON.parse(source);
		function get(){return a}
		function parse(){return JSON.parse(source).x}
		function read(){return a.x}
		function set(x){a.x=x}
	', 'snap.js')!
	mut owner := open_session(p, Config{}, Host{})!
	first := owner.call('get', []).value
	assert first.obj.shared_fields
	before := owner.checkpoint()
	mut other := open_session(compile('function write(obj){obj.x=41}', 'writer.js')!, Config{}, Host{})!
	assert other.call('write', [first]).report.ok
	assert !first.obj.shared_fields
	assert owner.call('read', []).value.n == 41
	assert owner.call('parse', []).value.n == 2
	owner.restore(before)!
	assert owner.call('read', []).value.n == 2
	owner.call('set', [num(13)])
	assert owner.call('read', []).value.n == 13
	assert owner.call('parse', []).value.n == 2
}

fn test_static_method_lookup_keeps_getters_and_special_receivers() ! {
	for source, expected in {
		'let hits=0;const a={get f(){hits++;return function(){return this.n}},n:6};a.f()+hits':            '7'
		'const a={x:8, f(){return this.x}};a.f()':                                                         '8'
		'let hits=0;const a=new Proxy({f(){return 6}},{get(t,k){hits++;return t[k]}});a.f()+hits':         '7'
		'const a=new Map();a.set(1,9);a.get(1)':                                                           '9'
		'const x=new Date(3000);x.getTime()':                                                              '3000'
		'const a=new Number(12);a.toFixed(2)':                                                             '12.00'
		'const a=new Uint8Array([3,6]);a.at(-1)':                                                          '6'
		'let seen=0;Object.defineProperty(JSON,"parse",{get(){seen++;return x=>x*2}});JSON.parse(4)+seen': '9'
		'const o={parse:JSON.parse};o.parse("14")+1':                                                      '15'
		'const xs=[2,3];xs.map=fn=>fn(12);xs.map(x=>x+2)':                                                 '14'
	} {
		p := compile(source, 'method.js')!
		fast := execute(p, Config{})
		assert fast.ok, fast.error
		assert fast.result == expected, source
		assert fast == execute(p, Config{ timeout_ms: 5000 })
	}
}

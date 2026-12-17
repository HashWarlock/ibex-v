module ibex

fn proxy_result(source string) !string {
	report := execute(compile(source, 'proxy.js')!, Config{})
	assert report.ok, report.error + ' ' + report.trace.str()
	return report.result
}

fn test_proxy_forwarding_receiver_and_trap_order() ! {
	assert proxy_result('
		const log = [], o = {a:1, b:2};
		const p = new Proxy(o, {
			get(t,k,r){log.push("get:"+k); return Reflect.get(t,k,r)},
			set(t,k,v,r){log.push("set:"+k); return Reflect.set(t,k,v*2,r)},
			has(t,k){log.push("in:"+k); return Reflect.has(t,k)},
			deleteProperty(t,k){log.push("del:"+k); return Reflect.deleteProperty(t,k)}
		});
		p.c=3;
		const a=p.a, b="b" in p;
		delete p.b;
		[a,b,o.c,Object.keys(o).join(),log.join()].join("|");
	')! == '1|true|6|a,c|set:c,get:a,in:b,del:b'
	assert proxy_result('
		const proto={get doubled(){return this.n*2},set doubled(n){this.n=n/2}};
		const o={n:5};
		const before=Reflect.get(proto,"doubled",o);
		Reflect.set(proto,"doubled",22,o);
		const p=new Proxy(proto,{get(t,k,r){return k==="n"?3:Reflect.get(t,k,r)}});
		[before,o.n,p.doubled].join();
	')! == '10,11,6'
}

fn test_proxy_callable_constructor_and_revocation() ! {
	assert proxy_result('
		const fn=new Proxy(function(x){return this.n+x},{
			factor:3,apply(t,r,a){return this.factor*Reflect.apply(t,r,a)}
		});
		function Item(x){this.x=x}
		const C=new Proxy(Item,{construct(t,a,n){return new t(a[0]*2)}});
		const x=new C(4);
		[fn.call({n:2},5),x.x,x instanceof C,x instanceof Item].join();
	')! == '21,8,true,true'
	assert proxy_result('
		const {proxy:p,revoke}=Proxy.revocable((x)=>x+1,{});
		const first=p(3); revoke(); revoke();
		let failed=false;
		try { p(4); } catch(e) {failed=e instanceof TypeError}
		[first,failed].join();
	')! == '4,true'
}

fn test_proxy_own_keys_and_descriptors() ! {
	assert proxy_result('
		const s=Symbol("x"),o={b:2,[s]:3};
		const p=new Proxy(o,{
			ownKeys(){return [s,"z","b"]},
			getOwnPropertyDescriptor(t,k){
				if(k==="z")return {configurable:true,enumerable:true,value:8};
				return Reflect.getOwnPropertyDescriptor(t,k)
			},
			get(t,k){return k==="z"?8:t[k]}
		});
		[Reflect.ownKeys(p)[0]===s,Object.keys(p).join(),Object.values(p).join(),p[s]].join("|");
	')! == 'true|z,b|8,2|3'
	assert proxy_result('
		const p=new Proxy({x:1},{
			defineProperty(t,k,d){return Reflect.defineProperty(t,k,d)}
		});
		p.x=2;
		Object.freeze(p);
		[Object.isFrozen(p),Reflect.set(p,"x",3),p.x].join();
	')! == 'true,false,2'
}

fn test_proxy_invariants_and_revoked_arrays() ! {
	for body in [
		'new Proxy(1,{})',
		'Proxy({}, {})',
		'new Proxy({},{get:42}).a',
		'new Proxy(t,{get(){return 2}}).a',
		'new Proxy(t,{set(){return true}}).a=2',
		'"a" in new Proxy(t,{has(){return false}})',
		'Reflect.deleteProperty(new Proxy(t,{deleteProperty(){return true}}),"a")',
		'Reflect.ownKeys(new Proxy(t,{ownKeys(){return []}}))',
		'Reflect.ownKeys(new Proxy({},{ownKeys(){return ["x","x"]}}))',
		'Object.getOwnPropertyDescriptor(new Proxy(t,{getOwnPropertyDescriptor(){}}),"a")',
		'Object.getPrototypeOf(new Proxy(t,{getPrototypeOf(){return null}}))',
		'const {proxy,revoke}=Proxy.revocable([],{}); revoke(); Array.isArray(proxy)',
	] {
		r := execute(compile('const t=Object.freeze({a:1});' + body, 'invariants.js')!, Config{})
		assert !r.ok && r.error.contains('TypeError'), body + ' ' + r.error
	}
}

fn test_proxy_prototypes_and_array_access() ! {
	assert proxy_result('
		const p=new Proxy({},{
			has(t,k){return k==="virtual"},
			getPrototypeOf(){return Array.prototype}
		});
		["virtual" in Object.create(p), p instanceof Array, Array.prototype.isPrototypeOf(p)].join();
	')! == 'true,true,true'
	assert proxy_result('
		const log=[], raw=[1,2];
		const p=new Proxy(raw,{
			get(t,k,r){return k==="1"?9:Reflect.get(t,k,r)},
			set(t,k,v,r){log.push(k);return Reflect.set(t,k,v,r)}
		});
		p.push(3);
		[Array.isArray(p),p.join(),p.map(x=>x*2).join(),raw.join(),log.join()].join("|");
	')! == 'true|1,9,3|2,18,6|1,2,3|2,length'
}

fn test_proxy_checkpoint_and_revoker_aliases() ! {
	program := compile('
		const {proxy,revoke}=Proxy.revocable({n:1}, {
			count:0, get(t,k){return ++this.count+t[k]}
		});
		function read(){return proxy.n}
		function stop(){revoke();revoke()}
	', 'checkpoint.js')!
	mut s := open_session(program, Config{}, Host{})!
	before := s.checkpoint()
	for _ in 0 .. 2 {
		assert s.call('read', []).report.result == '2'
		assert s.call('stop', []).report.ok
		assert !s.call('read', []).report.ok
		s.restore(before)!
	}
}

fn test_proxy_trap_recursion_is_bounded() ! {
	program := compile('const p=new Proxy({},{get(t,k){return p[k]}});p.x', 'proxy.js')!
	r := execute(program, Config{})
	assert r.exit_code == 1 && r.error.contains('RangeError')
	assert execute(program, Config{ fuel: 25 }).exit_code == 3
}

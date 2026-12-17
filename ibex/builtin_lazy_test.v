module ibex

fn test_intrinsics_are_created_once_per_realm_and_preserved_by_restore() ! {
	program := compile('
		function math(){return Math}
		function mutate(){Math.round = x=>x+10;return Math.round(2)}
		function result(){return Math.round(2.4)}
		function proto(){return TypeError.prototype}
	', 'intrinsics.js')!
	mut first := open_session(program, Config{}, Host{})!
	mut other := open_session(program, Config{}, Host{})!
	pending := first.vm.root.values['Math'] or { return error('Missing Math binding') }
	assert voidptr(pending.obj) == voidptr(deferred_intrinsic)
	checkpoint := first.checkpoint()
	for _, item in first.vm.root.values {
		assert voidptr(item.obj) != voidptr(deferred_intrinsic)
	}
	math := first.call('math', []).value
	proto := first.call('proto', []).value
	assert !strict_equal(math, other.call('math', []).value)
	assert !strict_equal(proto, other.call('proto', []).value)
	assert first.call('mutate', []).value.n == 12
	assert other.call('result', []).value.n == 2
	first.restore(checkpoint)!
	assert strict_equal(math, first.call('math', []).value)
	assert strict_equal(proto, first.call('proto', []).value)
	assert first.call('result', []).value.n == 2
}

fn test_intrinsic_placeholder_is_private_and_host_values_win() ! {
	program := compile('function math(){return Math}function reflect(){return Reflect.version}', 'host.js')!
	custom := object({
		'version': num(5)
	})
	mut session := open_session(program, Config{}, Host{
		globals: {
			'Math':    custom
			'Reflect': custom
		}
	})!
	before := session.checkpoint()
	assert strict_equal(custom, session.call('math', []).value)
	assert session.call('reflect', []).value.n == 5
	session.restore(before)!
	assert strict_equal(custom, session.call('math', []).value)
}

fn test_intrinsic_prototype_lookup_uses_the_realm_value() ! {
	for source in [
		'const x=Math; const y=JSON; x===Math && y===JSON && x!==y && y!==Reflect && Reflect!==console',
		'Object.getPrototypeOf(new TypeError("bad"))===TypeError.prototype && TypeError.prototype.name==="TypeError"',
		'Object.getPrototypeOf(new Map())===Map.prototype && Object.getPrototypeOf(new Set())===Set.prototype',
		'Object.getPrototypeOf(/x/)===RegExp.prototype && Object.getPrototypeOf(Promise.resolve(1))===Promise.prototype',
		'const r=Reflect; r.get({x:7},"x")===7 && typeof Math.round==="function"',
	] {
		program := compile(source, 'intrinsic.js')!
		normal := execute(program, Config{})
		assert normal.ok, normal.error
		assert normal.result == 'true', source
		mut eager := new_machine(program, Config{}, Host{})!
		eager.materialize_builtins()
		assert normal == eager.run(true, '', []).report
	}
}

fn test_direct_math_respects_identity_overrides_and_fuel() ! {
	program := compile('
		const v=Math.round(3.5);
		const obj=Math;
		Math.round=function(x){return this===obj ? x+10 : -99};
		console.log(v,Math.round(2),Math===obj)
	', 'math.js')!
	for n in 1 .. 80 {
		assert execute(program, Config{ fuel: u64(n) }) == execute(program, Config{ timeout_ms: 5000, fuel: u64(n) })
	}
	assert execute(program, Config{}).logs == ['4 12 true']
	probe := compile('function f(x){return Math.abs(x-1)+Math.sqrt(4)}', 'math.js')!
	mut s := open_session(probe, Config{}, Host{})!
	assert s.call('f', [num(-1)]).value.n == 4
	pending := s.vm.root.values['Math'] or { return error('Missing Math binding') }
	assert voidptr(pending.obj) == voidptr(deferred_intrinsic)
	assert execute(compile('function f(Math){return Math.abs(5)};f({abs:x=>x+2})', 'shadow.js')!, Config{}).result == '7'
}

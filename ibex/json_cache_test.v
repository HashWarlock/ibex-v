module ibex

fn test_json_cache_fresh_containers_and_reviver_side_effects() ! {
	program := compile(r'
		const line = "{\"a\":[{\"b\":3},[1,2]],\"d\":1,\"d\":2}";
		let calls = 0;
		let prev = null;
		for (let i=0; i<5; i++) {
			const obj = JSON.parse(line, function(key, val) {
				if (key === "b") { calls++; return val + calls; }
				return val;
			});
			if (obj === prev || (prev && (obj.a === prev.a || obj.a[0] === prev.a[0]))) throw "alias";
			if (obj.a[0].b !== calls + 3 || obj.a[1][1] !== 2 || obj.d !== 2) throw "mutated";
			obj.a[0].b = 100;
			obj.a[1].pop();
			delete obj.d;
			prev = obj;
		}
		JSON.stringify([calls, JSON.parse(line)]);
	', 'fresh.js')!
	cached := execute(program, Config{})
	assert cached.ok, cached.error
	assert cached.result == '[5,{"a":[{"b":3},[1,2]],"d":2}]'
	assert cached == execute(program, Config{ disable_memo: true })
}

fn test_json_cache_stringify_validates_key_order_and_runs_hooks() ! {
	program := compile(r'
		let calls = 0;
		let data = { a: 1, b: "x" };
		const wrapper = {toJSON: function() { calls++; return data; }};
		const results = [];
		results.push(JSON.stringify(wrapper));
		results.push(JSON.stringify(wrapper));
		delete data.a;
		data.a = 1;
		results.push(JSON.stringify(wrapper));
		data.a++;
		results.push(JSON.stringify(wrapper));
		Object.defineProperty(data, "a", {get: function(){ calls++; return 3; }, enumerable:true});
		results.push(JSON.stringify(wrapper));
		results.push(JSON.stringify(wrapper, ["a"]));
		results.join("|") + "/" + calls;
	', 'record.js')!
	cached := execute(program, Config{})
	assert cached.ok, cached.error
	assert cached.result == '{"a":1,"b":"x"}|{"a":1,"b":"x"}|{"b":"x","a":1}|{"b":"x","a":2}|{"b":"x","a":3}|{"a":3}/8'
	assert cached == execute(program, Config{ disable_memo: true })
}

fn test_json_cache_heap_failure_and_budget_match_uncached() ! {
	mut cached := Machine{ root: &Scope{}, remaining: 1_000_000 }
	mut normal := Machine{ root: &Scope{}, remaining: 1_000_000, config: Config{ disable_memo: true } }
	for method in ['JSON.parse', 'JSON.stringify'] {
		arg := if method == 'JSON.parse' {
			text('{"a":[1,2,{"z":0}],"y":7,"y":8}')
		} else {
			object({
				'x':       num(2)
				'b':       text('same')
				'ignored': Value{}
			})
		}
		for _ in 0 .. 3 {
			cached.json_method(method, [arg])!
			normal.json_method(method, [arg])!
			assert cached.remaining == normal.remaining
			assert cached.spent == normal.spent
		}
		if method == 'JSON.parse' {
			assert cached.json_cache.bytes > 0
			assert normal.json_cache.bytes == 0
		} else {
			assert cached.json_cache.record.bytes > 0
			assert normal.json_cache.record.bytes == 0
		}
		for limit in 0 .. 1250 {
			cached.remaining = limit
			normal.remaining = limit
			cached.exit_code = 1
			normal.exit_code = 1
			a := cached.json_method(method, [arg]) or { Value{} }
			b := normal.json_method(method, [arg]) or { Value{} }
			assert a.kind == b.kind
			assert a.s == b.s
			assert cached.exit_code == normal.exit_code
			assert cached.remaining == normal.remaining
			assert cached.spent == normal.spent
		}
		cached.remaining = 1_000_000
		normal.remaining = 1_000_000
	}
}

fn test_json_cache_retention_limits() ! {
	mut vm := Machine{ root: &Scope{}, remaining: 1_000_000 }
	for _ in 0 .. 3 {
		vm.json_parse('["' + 'x'.repeat(json_cache_source_limit) + '"]')!
		vm.json_parse('[' + '0,'.repeat(400) + '0]')!
		vm.json_method('JSON.stringify', [object({
			'a': text('x'.repeat(4096))
		})])!
	}
	assert vm.json_cache.source == ''
	assert vm.json_cache.bytes == 0
	assert vm.json_cache.record.bytes == 0
}

fn test_cached_json_pairs_exact_matches_only() ! {
	mut vm := Machine{ root: &Scope{}, remaining: 100_000 }
	pairs := [text('a'), num(1), text('b'), text('ok')]
	if _ := vm.cached_json_pairs(pairs) {
		assert false
	}
	record := object({
		'a': num(1)
		'b': text('ok')
	})
	start := vm.remaining
	expected := vm.json_method('JSON.stringify', [record])!
	assert expected.s == '{"a":1,"b":"ok"}'
	charged := start - vm.remaining
	before := vm.remaining
	fuel := vm.spent
	actual := vm.cached_json_pairs(pairs) or { return error('Expected cached scalar record') }
	assert actual.s == expected.s
	assert before - vm.remaining == charged
	assert vm.spent == fuel
	for invalid in [
		[text('a'), num(1), text('a'), text('ok')],
		[text('b'), text('ok'), text('a'), num(1)],
		[text('a'), num(1), text('b'), num(2)],
		[text('a'), num(1), text('b'), object({})],
		[text('a'), text('1'), text('b'), text('ok')],
		[text('a'), num(1), text('b')],
		[text('a'), num(1)],
	] {
		available := vm.remaining
		if _ := vm.cached_json_pairs(invalid) {
			assert false
		}
		assert vm.remaining == available
	}
	vm.remaining = charged - 1
	if _ := vm.cached_json_pairs(pairs) {
		assert false
	}
	assert vm.remaining == charged - 1
	vm.remaining = 100_000
	mut disabled := Machine{ root: &Scope{}, config: Config{ disable_memo: true }, remaining: 100_000, json_cache: vm.json_cache }
	if _ := disabled.cached_json_pairs(pairs) {
		assert false
	}
	assert disabled.remaining == 100_000
	vm.json_method('JSON.stringify', [object({
		'toJSON': num(42)
	})])!
	if _ := vm.cached_json_pairs([text('toJSON'), num(42)]) {
		assert false
	}
}

fn test_json_template_eviction_and_session_restore_keep_leaves_isolated() ! {
	program := compile(r'
		const raw = "{\"nested\":{\"x\":1,\"y\":2}}";
		JSON.parse(raw); JSON.parse(raw);
		const a = JSON.parse(raw).nested;
		const b = JSON.parse(raw).nested;
		function edit() {
			JSON.parse("[0,1]"); JSON.parse("[0,1]");
			a.x++;
			delete a.y;
			b.z = 3;
			return JSON.stringify([a, b, JSON.parse(raw).nested]);
		}
	', 'restore.js')!
	mut session := open_session(program, Config{}, Host{})!
	saved := session.checkpoint()
	first := session.call('edit', [])
	assert first.report.ok, first.report.error
	assert first.value.s == '[{"x":2},{"x":1,"y":2,"z":3},{"x":1,"y":2}]'
	session.restore(saved)!
	replayed := session.call('edit', [])
	assert first.report == replayed.report
}

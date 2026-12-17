module ibex

fn collection_result(source string) !string {
	report := execute(compile(source, 'collections.js')!, Config{})
	assert report.ok, report.error + ' ' + report.trace.str()
	return report.result
}

fn test_collection_identity_and_same_value_zero() ! {
	assert collection_result('
		const key = {}, other = {};
		const m = new Map([[NaN, "nan"], [-0, "zero"], [1, "number"], ["1", "text"]]);
		m.set(key, "first").set(other, "second").set(0, "updated");
		m.set(null, "null").set(undefined, "missing");
		[m.size, m.get(0 / 0), m.get(+0), m.get(key), m.get(other), m.has({}),
		 m.get(1), m.get("1"), m.get(null), m.get(undefined), m.has(true),
		 m.constructor === Map, m instanceof Map, m instanceof Set].join("|");
	')! == '8|nan|updated|first|second|false|number|text|null|missing|false|true|true|false'
	assert collection_result('
		const s = new Set([-0, +0, NaN, NaN, "1", 1, true]);
		[s.size, s.has(NaN), 1 / s.keys().next().value, s.delete(0), s.delete(-0),
		 s.add(2) === s, [...s].join()].join("|");
	')! == '5|true|Infinity|true|false|true|NaN,1,1,true,2'
}

fn test_collection_live_iterators_and_reinsertion_order() ! {
	assert collection_result('
		const m = new Map([["a",1], ["b",2], ["c",3]]);
		const it = m.entries();
		const first = it.next().value;
		m.set("a",9); m.delete("b"); m.set("b",7);
		const rest = Array.from(it);
		m.set("d",8);
		[first.join(), rest.join(), it.next().done, [...m.keys()].join(),
		 [...m.values()].join()].join("|");
	')! == 'a,1|c,3,b,7|true|a,c,b,d|9,3,7,8'
	assert collection_result('
		const s = new Set("aba");
		const it = s.entries();
		const x = it.next().value;
		s.clear();
		s.add("c");
		[x.join(), it.next().value.join(), it.next().done, s.size].join("|");
	')! == 'a,a|c,c|true|1'
}

fn test_collection_for_each_and_iterable_conversion() ! {
	assert collection_result('
		const m = new Map([["a",1],["b",2]]);
		const log = [];
		m.forEach((v, k, ref) => {
			log.push(k + v);
			if (k === "a") { ref.delete("b"); ref.set("c", 4); }
		});
		const clone = new Map(m);
		for (const [k, v] of clone) log.push(k + v);
		const s = new Set(m.values());
		s.forEach((v, k, ref) => log.push((ref === s) && (k === v)));
		log.join();
	')! == 'a1,c4,a1,c4,true,true'
	assert collection_result('
		const a = {}, b = {};
		const m = Map.groupBy([4,6,7], (n, i) => i < 2 ? a : b);
		m.get(a).join() + ":" + m.get(b).join();
	')! == '4,6:7'
}

fn test_collection_checkpoint_restores_index_references_and_cursor() ! {
	p := compile('
		const m = new Map([["a",{n:1}],["b",{n:9}]]);
		const it = m.values();
		function tick() {
			const row = it.next().value;
			row.n++;
			m.delete("b"); m.set("c",{n:3});
			return [row.n, m.has("b"), m.size].join();
		}
	', 'state.js')!
	mut session := open_session(p, Config{}, Host{})!
	original := session.checkpoint()
	for _ in 0 .. 2 {
		assert session.call('tick', []).report.result == '2,false,2'
		assert session.call('tick', []).report.result == '4,false,2'
		session.restore(original)!
	}
}

fn test_collection_limits_and_invalid_inputs() ! {
	for source in ['Map()', 'Set()', 'new Map([1])', 'new Set(5)', 'new Set().forEach(3)'] {
		r := execute(compile(source, 'invalid.js')!, Config{})
		assert r.exit_code == 1 && r.error.contains('TypeError'), source
	}
	p := compile('new Set(data)', 'limits.js')!
	host := Host{
		globals: {
			'data': array_value([]Value{len: 8192, init: num(index)})
		}
	}
	assert execute_with_host(p, Config{ fuel: 50 }, host).report.exit_code == 3
	assert execute_with_host(p, Config{ max_heap_mb: 1 }, host).report.exit_code == 5
}

fn test_weak_collections_lack_key_enumeration_and_accept_frozen_objects() ! {
	assert collection_result('
		const key = Object.freeze({}), other = {};
		const m = new WeakMap([[key, undefined]]);
		const s = new WeakSet([key]);
		const before = [m.has(key), m.get(key), m.has(other), s.has(key), s.has(1),
		               m.size, m.entries, s.values, m.has(null), m.delete(3)];
		m.set(key, 4).set(other, 5);
		[before.join("|"), m.get(key), m.get(other), m.delete(key), m.delete(key),
		 s.delete(other), s.has(key), Object.keys(key).length].join("|");
	')! == 'true||false|true|false||||false|false|4|5|true|false|false|true|0'
	for source in ['new WeakMap().set(1, 2)', 'new WeakSet(["str"])',
		'new WeakSet([Symbol.for("global")])', '[...new WeakMap()]'] {
		r := execute(compile(source, 'weak.js')!, Config{})
		assert r.exit_code == 1 && r.error.contains('TypeError'), source
	}
}

fn test_weak_collection_key_identity_and_symbols() ! {
	assert collection_result('
		const a = Symbol("key"), b = Symbol("key");
		const m = new WeakMap([[a,1],[b,2],[Symbol.iterator,3]]);
		const strong = new Map([[a,4],[b,5]]);
		const set = new WeakSet([a,a]);
		[m.get(a), m.get(b), m.get(Symbol.iterator), m.has(Symbol.for("key")),
		 strong.size, strong.get(a), strong.get(b), set.has(a), set.has(b)].join();
	')! == '1,2,3,false,2,4,5,true,false'
}

fn test_weak_collection_private_associations_across_machines() ! {
	key := object({})
	host := Host{
		globals: {
			'key': key
		}
	}
	program := compile('
		const wm = new WeakMap();
		function write(n){ wm.set(key,n); }
		function read(){ return wm.get(key); }
	', 'weak.js')!
	mut a := open_session(program, Config{}, host)!
	mut b := open_session(program, Config{}, host)!
	assert a.call('write', [num(3)]).report.ok
	assert b.call('write', [num(4)]).report.ok
	assert a.call('read', []).report.result == '3'
	assert b.call('read', []).report.result == '4'
	checkpoint := a.checkpoint()
	assert a.call('write', [num(5)]).report.ok
	a.restore(checkpoint)!
	assert a.call('read', []).report.result == '3'
	assert b.call('read', []).report.result == '4'
}

fn test_collection_input_order_and_close_on_invalid_entry() ! {
	assert collection_result('
		const events = [];
		function* entries() {
			try {
				events.push("before");
				yield 1;
				events.push("after");
			} finally { events.push("closed"); }
		}
		try { new Map(entries()); } catch (e) { events.push(e.name); }
		events.join();
	')! == 'before,closed,TypeError'
	assert collection_result('
		const input = new Set([1,2]);
		const grouped = Map.groupBy(input, n => {
			if (n === 1) { input.delete(2); input.add(3); }
			return "all";
		});
		grouped.get("all").join();
	')! == '1,3'
	assert collection_result('
		const values = new Map([[1n,"big"],[1,"num"],["1","text"]]);
		[values.size,values.get(BigInt("1")),values.get(1),values.get("1")].join();
	')! == '3,big,num,text'
}

module ibex

fn symbol_result(source string) !string {
	program := compile(source, 'symbols.js')!
	report := execute(decode(encode(program)!)!, Config{})
	assert report.ok, report.error
	return report.result
}

fn test_symbol_identity_registration_and_property_keys() ! {
	assert symbol_result('
		const a = Symbol("secret"), b = Symbol("secret"), registered = Symbol.for("secret");
		const obj = { [a]: 10, "Symbol(secret)": 30 };
		obj[b] = 20;
		const keys = Object.getOwnPropertySymbols(obj);
		[typeof a,a.description,a.toString(),a.valueOf() === a,a === b,
		 registered === Symbol.for("secret"),Symbol.keyFor(registered),Symbol.keyFor(a) === undefined,
		 keys[0] === a,keys[1] === b,obj[a],obj[b],Object.keys(obj).join(),delete obj[a],a in obj].join(":")
	')! == 'symbol:secret:Symbol(secret):true:false:true:secret:true:true:true:10:20:Symbol(secret):true:false'
	assert symbol_result('
		const a = Symbol(), b = Symbol("");
		[a.description === undefined,b.description === "",Symbol.iterator === Symbol.iterator,
		 Symbol.for("Symbol.iterator") === Symbol.iterator,new Set([a,b,a]).size].join()
	')! == 'true,true,true,false,2'
	assert symbol_result('
		const run = Symbol("run");
		class Counter { [run]() { return this.n; } }
		const c = new Counter();
		c.n = 9;
		[run in c, c[run](), Object.getOwnPropertySymbols(c).length].join()
	')! == 'true,9,0'
}

fn test_symbol_iterators_observe_growth_and_stay_exhausted() ! {
	assert symbol_result('
		const a = [10], i = a[Symbol.iterator]();
		const first = i.next();
		a.push(20);
		const second = i.next();
		const last = i.next();
		a.push(30);
		[first.value, second.value, last.done, i.next().done, i[Symbol.iterator]() === i,
		 Array.from("A🐐B"[Symbol.iterator]()).length, [...new Uint8Array([9,10])].join("-")].join()
	')! == '10,20,true,true,true,3,9-10'
	assert symbol_result('
		const source = { last: 4, [Symbol.iterator]() {
			const end = this.last;
			return { i: 0, next() { return {value: ++this.i, done: this.i > end}; } };
		}};
		[...source].join("-") + ":" + Array.from(source, (v, i) => v + i).join("-")
	')! == '1-2-3-4:1-3-5-7'
}

fn test_symbol_iterator_close_and_exception_precedence() ! {
	assert symbol_result('
		let closed = 0, pulls = 0;
		const source = { [Symbol.iterator]() { return {
			next() { return { value: ++pulls, done: false }; },
			return() { closed++; return {done:true}; }
		}; }};
		function read() { for (const x of source) { return x; } }
		for (const x of source) { if (x < 2) continue; break; }
		[read(), closed, pulls].join()
	')! == '3,2,3'
	assert symbol_result('
		const source = { [Symbol.iterator]() { return {
			next() { return { value: 1 }; },
			return() { throw "secondary"; }
		}; }};
		const seen = [];
		try { for (const x of source) { throw "primary"; } } catch(e) { seen.push(e); }
		try { Array.from(source, () => { throw "map"; }); } catch(e) { seen.push(e); }
		try { for (const x of source) { break; } } catch(e) { seen.push(e); }
		seen.join()
	')! == 'primary,map,secondary'
}

fn test_symbol_protocol_rejects_invalid_results_and_bounds_infinite_values() ! {
	for source in ['Symbol.keyFor("x")', '[...{ [Symbol.iterator]() { return 3; } }]',
		'[...{ [Symbol.iterator]() { return {next(){ return null; }}; } }]',
		'for (const x of { [Symbol.iterator]() { return {next(){return {};}, return(){return 1;}}; } }) break;'] {
		report := execute(compile(source, 'bad.js')!, Config{})
		assert !report.ok && report.error.contains('TypeError'), source + ': ' + report.error
	}
	program := compile('
		const infinite = { [Symbol.iterator]() { return {next(){ return {value:1}; }}; } };
		[...infinite]
	', 'infinite.js')!
	assert execute(program, Config{ fuel: 100 }).exit_code == 3
	assert execute(program, Config{ max_heap_mb: 1 }).exit_code == 5
}

fn test_symbol_checkpoint_keeps_registry_slots_and_iterator_offset() ! {
	program := compile('
		const i = [1, 2, 3][Symbol.iterator]();
		const obj = { [Symbol.for("key")]: 10 };
		function tick() { obj[Symbol.for("key")] += i.next().value; return obj[Symbol.for("key")]; }
	', 'symbols.js')!
	mut session := open_session(program, Config{}, Host{})!
	checkpoint := session.checkpoint()
	assert session.call('tick', []).report.result == '11'
	assert session.call('tick', []).report.result == '13'
	session.restore(checkpoint)!
	assert session.call('tick', []).report.result == '11'
}

fn test_symbol_intrinsic_tags_and_aliases() ! {
	assert symbol_result('
		const table = Array.prototype[Symbol.unscopables];
		[table === [1,2][Symbol.unscopables], Object.getPrototypeOf(table) === null, table.at,
		 table.findLast, table.flatMap, table.push === undefined,
		 Array.prototype[Symbol.iterator] === Array.prototype.values,
		 Set.prototype[Symbol.iterator] === Set.prototype.keys,
		 Map.prototype[Symbol.iterator] === Map.prototype.entries,
		 Array[Symbol.species] === Array, Float32Array[Symbol.species] === Float32Array,
		 Math[Symbol.toStringTag], Reflect[Symbol.toStringTag],
		 Object.getPrototypeOf([][Symbol.iterator]())[Symbol.toStringTag],
		 Object.getPrototypeOf(""[Symbol.iterator]())[Symbol.toStringTag]].join(":")
	')! == 'true:true:true:true:true:true:true:true:true:true:true:Math:Reflect:Array Iterator:String Iterator'
}

fn test_sequence_iterator_sparse_and_detached_views() ! {
	assert symbol_result('
		const a = [];
		a[1025] = 4;
		const iter = a.values();
		let last;
		for (let i = 0; i < a.length; ++i) last = iter.next().value;
		const view = new Uint8Array([1,2,3]);
		const cursor = view.values();
		view.buffer.transfer();
		let error = false;
		try { cursor.next(); } catch (e) { error = e instanceof TypeError; }
		[last, new Uint8Array(a)[1025], error].join()
	')! == '4,4,true'
}

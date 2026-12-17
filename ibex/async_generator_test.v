module ibex

fn generator_logs(source string) ![]string {
	report := execute(compile(source, 'stream.js')!, Config{})
	assert report.ok, report.error + ' ' + report.trace.str()
	return report.logs
}

fn test_async_generator_serial_requests_and_rejected_yield() ! {
	assert generator_logs('
		async function* work() {
			try {
				const n = yield await Promise.resolve(1);
				yield n;
				yield Promise.reject("oops");
			} catch (e) { yield e; }
			finally { console.log("closed"); }
			return 3;
		}
		const it = work();
		Promise.all([it.next(), it.next(7), it.next(), it.next(), it.next()])
			.then(a => console.log(a.map(r => r.value + ":" + r.done).join()));
	')! == ['closed', '1:false,7:false,oops:false,3:true,undefined:true']
}

fn test_async_generator_return_invalid_receiver_and_tags() ! {
	assert generator_logs('
		async function* stream() { yield 1; }
		async function run() {
			const it = stream();
			const base = Object.getPrototypeOf(Object.getPrototypeOf(it));
			console.log(it[Symbol.asyncIterator]() === it, typeof it[Symbol.iterator], base[Symbol.toStringTag]);
			const r = await it.return(Promise.resolve(8));
			console.log(r.value,r.done);
			const prototype = Object.getPrototypeOf(stream).prototype;
			try { await prototype.next.call({}); }
			catch (e) { console.log(prototype.next.length,e instanceof TypeError); }
		}
		run();
	')! == ['true undefined AsyncGenerator', '8 true', '1 true']
}

fn test_for_await_both_iterator_protocols_and_close() ! {
	assert generator_logs('
		async function* stream() {
			try { yield Promise.resolve(3); yield 4; }
			finally { console.log("closed"); }
		}
		async function read() {
			for await (const n of [1, Promise.resolve(2)]) console.log(n);
			for await (const n of stream()) { console.log(n); break; }
			const custom = { [Symbol.asyncIterator]() {
				return {
					next(){ return Promise.resolve({value:5, done:false}); },
					return(){ console.log("done"); return Promise.resolve({done:true}); }
				};
			} };
			for await (const n of custom) { console.log(n); break; }
		}
		read();
	')! == ['1', '2', '3', 'closed', '5', 'done']
	assert generator_logs('
		const input = { [Symbol.iterator]() {
			return {
				next() { return {value:Promise.reject("bad"),done:false}; },
				return(){ console.log("closed"); return {done:true}; }
			};
		} };
		async function read() { for await (const n of input) console.log(n); }
		read().catch(e => console.log(e));
	')! == ['closed', 'bad']
}

fn test_async_generator_checkpoint_preserves_pending_requests() ! {
	program := compile('
		const pause = Promise.withResolvers();
		async function* sequence() { yield await pause.promise; yield 8; }
		const it = sequence();
		it.next().then(r => console.log(r.value));
		it.next().then(r => console.log(r.value));
		function start(n) { pause.resolve(n); }
	', 'queue.js')!
	mut session := open_session(program, Config{}, Host{})!
	snapshot := session.checkpoint()
	assert session.call('start', [num(2)]).report.logs == ['2', '8']
	session.restore(snapshot)!
	assert session.call('start', [num(4)]).report.logs == ['4', '8']
}

fn test_async_generator_budget_failures_propagate() ! {
	program := compile('
		async function* g(){ while(true) yield 1; }
		async function loop(){ for await(const item of g()) {} }
		loop().catch(() => 0);
	', 'endless.js')!
	assert execute(program, Config{ fuel: 200 }).exit_code == 3
	assert execute(program, Config{ max_heap_mb: 1 }).exit_code == 5
}

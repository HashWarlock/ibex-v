module ibex

fn promise_logs(source string) ![]string {
	report := execute(compile(source, 'jobs.js')!, Config{})
	assert report.ok, report.error + ' ' + report.trace.str()
	return report.logs
}

fn test_promise_fifo_and_adoption() ! {
	assert promise_logs('
		const p = Promise.withResolvers();
		const log = [];
		p.promise.then(v => log.push(v)).then(() => console.log(log.join()));
		queueMicrotask(() => log.push("first"));
		p.resolve("second");
		p.reject("ignored");
		log.push("now");
		queueMicrotask(() => log.push("third"));
	')! == ['now,first,second,third']
	assert promise_logs('
		const p = Promise.resolve(5);
		const thenable = { n: 7, then(yes,no) { yes(this.n); no(8); throw 9; } };
		const adopted = new Promise((yes,no) => { yes(thenable); no(42); });
		console.log(p === Promise.resolve(p), p instanceof Promise);
		Promise.all([adopted, p.then(n => Promise.resolve(n*2))]).then(a => console.log(a.join()));
	')! == ['true true', '7,10']
}

fn test_promise_exception_identity_and_finally() ! {
	assert promise_logs('
		const reason = { message: "boom" };
		const p = new Promise(() => { throw reason; });
		p.catch(e => { console.log(e === reason); throw new Error("caught"); })
		 .finally(() => "discarded")
		 .catch(e => console.log(e.message));
	')! == ['true', 'caught']
	assert promise_logs('
		Promise.resolve(9).finally(() => Promise.reject("override"))
			.catch(e => console.log(e));
	')! == ['override']
	assert promise_logs('
		const p = Promise.resolve(1).then(() => p);
		p.catch(e => console.log(e instanceof TypeError));
	')! == ['true']
}

fn test_promise_combinators_and_empty_inputs() ! {
	assert promise_logs('
		const pending = new Promise(() => {});
		const bad = Promise.reject("bad"), ok = Promise.resolve("ok");
		Promise.race([pending,bad,ok]).catch(v => console.log("race",v));
		Promise.any([bad,ok,pending]).then(v => console.log("any",v));
		Promise.allSettled([ok, bad]).then(a => console.log(a[0].status,a[0].value,a[1].status,a[1].reason));
		Promise.all(new Set([1,2,1])).then(a => console.log(a.join()));
	')! == ['race bad', 'any ok', 'fulfilled ok rejected bad', '1,2']
	assert promise_logs('
		Promise.all([]).then(a => console.log(a.length));
		Promise.race([]).then(() => console.log("never"));
		Promise.any([]).catch(e => console.log(e.name, e.errors.length));
		Promise.any([Promise.reject("a"),Promise.reject("b")]).catch(e => console.log(e.errors.join()));
		Promise.all(123).catch(e => console.log(e instanceof TypeError));
	')! == ['0', 'AggregateError 0', 'true', 'a,b']
}

fn test_promise_rejections_and_resource_failures() ! {
	assert promise_logs('
		const p = Promise.reject("late");
		queueMicrotask(() => p.catch(e => console.log(e)));
	')! == ['late']
	fail := execute(compile('Promise.reject("orphan")', 'reject.js')!, Config{})
	assert fail.exit_code == 1 && fail.error.contains('orphan')
	denied := compile('Promise.resolve(1).then(v => console.log(v)).catch(() => 0)', 'deny.js')!
	assert execute(denied, Config{ allow_console: false }).exit_code == 6
	repeat := compile('function again(){queueMicrotask(again);} again();', 'repeat.js')!
	assert execute(repeat, Config{ fuel: 100 }).exit_code == 3
	assert execute(repeat, Config{ max_heap_mb: 1 }).exit_code == 5
	executor := compile('new Promise(() => {while(true) {}}).catch(() => 0);', 'limit.js')!
	assert execute(executor, Config{ fuel: 100 }).exit_code == 3
}

fn test_promise_checkpoint_pending_chain_and_aborted_turn() ! {
	program := compile('
		const deferred = Promise.withResolvers();
		Promise.all([1,deferred.promise]).then(a => console.log(a.join()));
		function finish(n) { deferred.resolve(n); }
		function abort() { queueMicrotask(() => console.log("stale")); throw 1; }
	', 'pending.js')!
	mut session := open_session(program, Config{}, Host{})!
	snapshot := session.checkpoint()
	assert session.call('abort', []).report.exit_code == 1
	assert session.call('finish', [num(2)]).report.logs == ['1,2']
	assert session.call('finish', [num(3)]).report.logs.len == 0
	session.restore(snapshot)!
	assert session.call('finish', [num(4)]).report.logs == ['1,4']
	session.restore(snapshot)!
	assert session.call('finish', [num(6)]).report.logs == ['1,6']
}

fn test_async_promise_resume_order_and_rejection() ! {
	assert promise_logs('
		async function work(n) {
			console.log("entered");
			const value = (n + 1) + await Promise.resolve(2);
			try { await Promise.reject("failed"); }
			catch (e) { console.log(e); }
			return value;
		}
		work(5).then(x => console.log(x));
		queueMicrotask(() => console.log("queued"));
		console.log("sync");
	')! == ['entered', 'sync', 'queued', 'failed', '8']
	assert promise_logs('
		async function fail() { await 1; throw 7; }
		fail().catch(e => console.log(e));
	')! == ['7']
	denied := compile('async function f(){await 1;console.log(1);}f().catch(() => 0);', 'async.js')!
	assert execute(denied, Config{ allow_console: false }).exit_code == 6
}

fn test_async_checkpoint_preserves_suspended_scope_and_catch() ! {
	program := compile('
		const p = Promise.withResolvers();
		async function wait() {
			const saved = { total:10 };
			try { saved.total += await p.promise; }
			catch (e) { saved.total -= e; }
			return saved.total;
		}
		wait().then(n => console.log(n));
		function accept(n) { p.resolve(n); }
		function refuse(n) { p.reject(n); }
	', 'suspended.js')!
	mut session := open_session(program, Config{}, Host{})!
	snapshot := session.checkpoint()
	assert session.call('accept', [num(3)]).report.logs == ['13']
	session.restore(snapshot)!
	assert session.call('refuse', [num(4)]).report.logs == ['6']
	session.restore(snapshot)!
	assert session.call('accept', [num(1)]).report.logs == ['11']
}

fn test_promise_all_handles_prior_inputs_when_iterator_throws() ! {
	assert promise_logs('
		function* inputs() {
			yield Promise.reject("first");
			throw "iterator failed";
		}
		Promise.all(inputs()).catch(e => console.log(e));
	')! == ['iterator failed']
}

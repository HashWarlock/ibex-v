module linked

import crypto.rand
import expo
import json2
import os

fn test_real_realm_description_and_deadline() ! {
	code := compile_fixture('function spin(){ while (true) {} }')!
	mut session := open(code, Config{ describe: true, timeout_ms: 10, fuel: max_u64 })!
	defer { session.close() }
	assert session.describe(false)!.contains('locked_down: true')
	realm := session.describe(true)!
	assert realm.contains('"realm":') && realm.contains('"lockedDown":true')
	assert session.run_json()!.contains('"realm":')
	stop := session.call('spin')!
	assert stop.exit_code == 4 && !stop.ok
	assert stop.error?.reason == 'deadline_exceeded'
}

// Compile actual IBC with the same compiler shipped beside the V binary.
fn compile_fixture(source string) ![]u8 {
	id := rand.bytes(16)!
	dir := os.join_path(os.temp_dir(), 'ibex-linked-' + id.hex())
	os.mkdir(dir, mode: 0o700)!
	defer { os.rmdir_all(dir) or {} }
	input := os.join_path(dir, 'fixture.js')
	output := os.join_path(dir, 'fixture.ibc')
	os.write_file(input, source)!
	mut compiler := os.new_process(os.join_path(@VMODROOT, 'bin', 'ibex3c'))
	defer { compiler.close() }
	mut env := os.environ()
	env['IBEX3_FEEDBACK'] = 'off'
	compiler.set_environment(env)
	compiler.set_args([input, '-o', output])
	compiler.wait()
	if compiler.code != 0 { return error('ibex3c exited with status ${compiler.code}') }
	return os.read_bytes(output)!
}

fn test_run_once_persistent_calls_and_shared_close() ! {
	mut code := compile_fixture('let n = 0;
		function tick() { return ++n; }
		function label() { return "number"; }')!
	mut session := open(code, Config{ call: 'tick' })!
	defer { session.close() }
	code[0] = 0 // open owns a copy of the bytecode.
	if _ := session.call('tick') {
		assert false, 'call before run'
	}
	first := session.run()!
	assert first.ok && first.result? == '1'
	if _ := session.run() {
		assert false, 'second module initialization'
	}
	assert session.call_number('tick')! == 2.0
	if _ := session.call_number('label') {
		assert false, 'string returned as a number'
	}
	mut alias := session
	assert alias.call('tick')!.result? == '3'
	alias.close()
	if _ := session.call_number('tick') {
		assert false, 'call after close'
	}
	session.close()
}

fn test_fast_call_propagates_guest_failure_and_clears_logs() ! {
	code := compile_fixture('function fail() { console.error("private"); throw "bad"; }
		function noisy() { console.log("discarded"); return 7; }
		function ok() { return 42; }')!
	mut session := open(code, Config{})!
	defer { session.close() }
	session.run()!
	if _ := session.call_number('fail') {
		assert false, 'expected guest error'
	} else {
		assert err.code() == 1 && err.msg().contains('bad')
	}
	assert session.last_exit_code() == 1
	assert session.call_number('noisy')! == 7
	report := session.call('ok')!
	assert report.ok && report.result? == '42'
	assert report.logs.len == 0 && session.last_exit_code() == 0
}

fn test_clock_heap_and_reproducible_random_stream() ! {
	code := compile_fixture('function clock() { return Date.now(); }
		function draw() { return Math.random(); }')!
	cfg := Config{ call: 'clock', now_ms: 123, seed: 42, max_heap_mb: 8 }
	mut first := open(code, cfg)!
	defer { first.close() }
	report := first.run()!
	assert report.result? == '123'
	assert report.heap?.max_heap_bytes == 8 * 1024 * 1024
	a := first.call_number('draw')!
	b := first.call_number('draw')!
	assert a != b
	mut replay := open(code, cfg)!
	defer { replay.close() }
	replay.run()!
	assert replay.call_number('draw')! == a
	assert replay.call_number('draw')! == b
	mut other := open(code, Config{ seed: 43 })!
	defer { other.close() }
	other.run()!
	assert other.call_number('draw')! != a
}

fn test_json_owns_logs_and_preserves_thrown_errors() ! {
	code := compile_fixture('console.info("start");
		function fail() { console.warn("before"); throw new Error("bad quote"); }')!
	mut session := open(code, Config{})!
	defer { session.close() }
	opened := session.run_json()!
	assert session.last_exit_code() == 0
	failed := session.call_json('fail')!
	assert session.last_exit_code() == 1
	session.close()
	initial := json2.decode[expo.Report](opened)!
	assert initial.logs == [expo.LogEntry{'info', 'start'}]
	report := json2.decode[expo.Report](failed)!
	assert !report.ok && report.exit_code == 1
	assert report.logs == [expo.LogEntry{'warn', 'before'}]
	assert report.error?.kind == 'thrown'
	assert report.diagnostic().contains('bad quote')
}

fn test_fuel_resets_each_turn_but_not_between_init_and_entry() ! {
	source := 'function count() {
		let total = 0;
		for (let i = 0; i < 100; i++) total += i;
		return total;
	}
	function twice() { count(); return count(); }'
	mut separate := open(compile_fixture(source)!, Config{ fuel: 40 })!
	defer { separate.close() }
	separate.run()!
	for _ in 0 .. 3 {
		report := separate.call('count')!
		assert report.ok && report.result? == '4950'
		assert report.fuel_spent > 20 && report.fuel_spent <= 40
	}
	stop := separate.call('twice')!
	assert !stop.ok && stop.exit_code == 3
	assert stop.fuel_spent == 40 && stop.error?.reason == 'out_of_fuel'
	if _ := separate.call('count') {
		assert false, 'call after exhausted turn'
	}
	mut combined := open(compile_fixture(source + '\ncount();')!, Config{ call: 'count', fuel: 40 })!
	defer { combined.close() }
	failed := combined.run()!
	assert !failed.ok && failed.exit_code == 3
	assert failed.fuel_spent == 40
	assert failed.error?.reason == 'out_of_fuel'
	if _ := combined.call('count') {
		assert false, 'call after failed initialization'
	}
}

fn test_invalid_bytecode_is_reported_without_running() ! {
	mut session := open('bad ibc'.bytes(), Config{})!
	defer { session.close() }
	report := session.run()!
	assert !report.ok && report.exit_code == 2
	assert report.error?.kind == 'verify'
	if _ := session.call('missing') {
		assert false, 'call on invalid bytecode'
	}
}

fn test_invalid_config_is_rejected_before_execution() {
	for cfg in [
		Config{ max_heap_mb: 3 },
		Config{ max_heap_mb: 2046 },
		Config{ timeout_ms: -1 },
		Config{ call: 'f\x00x' },
	] {
		open([]u8{}, cfg) or {
			assert err.code() == 2
			continue
		}
		assert false, cfg.str()
	}
}

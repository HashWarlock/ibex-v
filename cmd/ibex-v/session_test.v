module main

import ibex
import os

fn test_session_inputs_and_options() ! {
	for input in ['counter.js', 'counter.ts', 'counter.vib'] {
		opts := parse_args(['session', '--json', input, '--fuel=50', '--timeout-ms=100',
			'--max-heap-mb=8', '--seed=7', '--now-ms=42', '--no-console'])!
		assert opts.config.fuel == 50 && !opts.config.allow_console
		assert opts.input == input
	}
	assert parse_args(['session', '--json', '--cache-dir=private', '-e', '42'])!.cache_dir == 'private'
	for args in [
		['session', 'a.js'],
		['session', '--json', '-'],
		['session', '--json', '--engine=expo', 'a.js'],
		['session', '--json', '-e', '1', '--call=f'],
		['session', '--json', '--describe', 'a.vib'],
		['session', '--json', '--print-result', 'a.js'],
		['session', '--json', '--print-fuel', 'a.js'],
		['session', '--json', '--cache-dir=x', 'a.vib'],
		['session', '--json', '-o', 'a.vib', 'a.js'],
	] {
		parse_args(args) or { continue }
		assert false, args.str()
	}
}

fn test_command_shape() ! {
	assert parse_command('{"op":"call","call":"hello_2"}')!.call == 'hello_2'
	assert parse_command('{"op":"reset"}\r\n')!.op == 'reset'
	for line in [
		'{',
		'[]',
		'{}',
		'{"op":"call"}',
		'{"op":"call","call":true}',
		'{"op":"close","op":"reset"}',
		'{"op":"reset","call":"x"}',
		'{"op":"load","path":"x"}',
		'{"op":"call","call":"test","args":[]}',
		'{"op":"call","call":"x.y"}',
		'{"op":"call","call":"1"}',
		'{"op":"call","call":"' + 'x'.repeat(129) + '"}',
	] {
		parse_command(line) or { continue }
		assert false, line
	}
}

fn test_oversized_frame_is_discarded_before_next_command() ! {
	dir := expo_temp()!
	defer { os.rmdir_all(dir) or {} }
	path := os.join_path(dir, 'commands')
	os.write_file(path, 'x'.repeat(max_command_bytes * 3) + '\n{"op":"close"}\n')!
	mut input := os.open(path)!
	defer { input.close() }
	mut buf := []u8{len: max_command_bytes + 1}
	assert read_command(input, mut buf)! == -1
	n := read_command(input, mut buf)!
	assert parse_command(buf[..n].bytestr())!.op == 'close'
	assert read_command(input, mut buf)! == 0
}

fn test_session_persists_recovers_and_resets() ! {
	program := ibex.compile('let count = 0;
		function next(){ count++; return count; }
		function fail(){ count++; throw "oops"; }
		function spin(){ while(true) {} }
		console.log("open");', 'counter.ts')!
	config := ibex.Config{ fuel: 100 }
	mut worker := SessionWorker{ program: program, config: config, session: ibex.open_session(program, config, ibex.Host{})! }
	assert worker.session.initial.report.logs == ['open']
	next := parse_command('{"op":"call","call":"next"}')!
	assert worker.handle(next).result == '1'
	assert worker.handle(SessionCommand{'call', 'fail'}).exit_code == 1
	assert worker.handle(SessionCommand{'call', 'spin'}).exit_code == 3
	assert worker.handle(next).result == '3'
	assert worker.handle(parse_command('{"op":"reset"}')!).logs == ['open']
	assert worker.handle(next).result == '1'
	assert worker.handle(parse_command('{"op":"close"}')!).result == 'closed'
}

fn test_worker_only_accepts_fixed_files_and_bounded_controls() ! {
	good := ['--mcp-worker', '--json', '--timeout-ms=1000']
	assert parse_args(['--mcp-worker', '--json', '--timeout-ms=1000', 'program.vib'])!.replay_worker
	for extra in [
		['-'],
		['-e', 'input.js'],
		['../input.js'],
		['other.vib'],
		['source.ts'],
		['session', 'program.vib'],
		['--engine', 'expo', 'program.ibc'],
		['--describe', 'input.js'],
		['--call=f', 'program.vib'],
		['--seed=9007199254740992', 'program.vib'],
		['--max-heap-mb=3', 'program.vib'],
		['--max-heap-mb=65', 'program.vib'],
		['--fuel=0', 'input.js'],
		['--fuel=10000001', 'program.vib'],
		['--now-ms=-8640000000000001', 'program.vib'],
		['--cache-dir=cache', 'input.js'],
	] {
		mut args := good.clone()
		args << extra
		parse_args(args) or { continue }
		assert false, args.str()
	}
	for args in [
		['--mcp-worker', '--json', 'program.vib'],
		['--mcp-worker', '--json', '--timeout-ms=3001', 'program.vib'],
		['--mcp-worker', '--timeout-ms=1000', 'program.vib'],
	] {
		parse_args(args) or { continue }
		assert false, args.str()
	}
}

fn test_session_canonical_frame_validates_identifier_and_renders_escaped_results() ! {
	assert parse_command('{"op":"call","call":"price_2"}\n')!.call == 'price_2'
	for command in [
		'{"op":"call","call":"f","call":"g"}\n',
		'{"op":"call","call":"bad name"}\n',
		'{"op":"call","call":"a',
		'{"op":"call","call":"a\x00b"}\n',
		'{"op":"call","call":"1"}\n',
		'{"op":"call","call":"' + 'z'.repeat(129) + '"}\n',
	] {
		parse_command(command) or { continue }
		assert false, command
	}
	program := ibex.compile('function read(){return "ok\\n\\\"quoted\\\" é";}', 'string.js')!
	config := ibex.Config{}
	mut worker := SessionWorker{ program: program, config: config, session: ibex.open_session(program, config, ibex.Host{})! }
	command := SessionCommand{'call', 'read'}
	assert worker.reply(command)! == render_json(worker.handle(command), Options{})
}

fn test_replay_restarts_module_every_time_and_shares_a_single_budget() ! {
	p := ibex.compile('let n=0; function read(){return ++n;}', '<stdin>')!
	worker := ReplayWorker{ program: p, config: ibex.Config{} }
	next := SessionCommand{'call', 'read'}
	answer := ibex.execute(p, ibex.Config{ call: 'read' })
	assert answer.ok && answer.result == '1'
	for _ in 0 .. 3 {
		assert worker.reply(next)! == render_json(answer, Options{})
	}
	short := ReplayWorker{ program: p, config: ibex.Config{ fuel: answer.fuel_spent - 1 } }
	assert short.reply(next)!.contains('"exitCode":3')
	assert worker.reply(SessionCommand{'reset', ''})! == render_json(ibex.execute(p, ibex.Config{}), Options{})
}

fn test_private_session_rejects_unoffered_counts_and_never_changes_the_public_protocol() ! {
	opts := parse_args(['session', '--json', '--mcp-session', '--timeout-ms=1000', 'program.vib'])!
	p := ibex.compile('function f(){return 42;}', 'worker.js')!
	mut w := SessionWorker{ program: p, config: opts.config, session: ibex.open_session(p, opts.config, ibex.Host{})! }
	call := '{"op":"call","call":"f"}'
	for bad in ['1 ', '0x ', '-1 ', '00 ', '100 ', ''] {
		w.private_reply(bad + call) or { continue }
		assert false, bad
	}
	offered, _ := w.private_reply('0 ' + call)!
	assert offered.starts_with('64 ')
	for bad in ['65 ' + call, '3 {"op":"close"}', '1 {"op":"reset"}'] {
		w.private_reply(bad) or { continue }
		assert false, bad
	}
	paid, _ := w.private_reply('63 ' + call)!
	assert paid == offered
	reset, _ := w.private_reply('0 {"op":"reset"}')!
	assert reset.starts_with('0 ') && w.credit_limit == 0
	assert w.reply(parse_command(call)!)!.starts_with('{')
	parse_command('1 ' + call) or { return }
	assert false
}

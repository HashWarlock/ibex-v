module main

$if ibex_linked ? {
	import expo
	import json2
	import linked
	import os
}

fn test_linked_requires_a_matching_build_and_ibc_options() ! {
	args := ['--engine=linked', 'work.ibc']
	$if ibex_linked ? {
		assert parse_args(args)!.engine == 'linked'
		assert parse_args(['--engine=linked', '--json', '--describe'])!.command == 'describe'
		assert parse_args(['--engine=linked', 'session', '--json', 'work.ibc'])!.command == 'session'
		assert parse_args(['--engine=linked', 'compile', 'work.tsx', '-o', 'work.ibc'])!.command == 'compile'
		for invalid in [
			['--engine=linked', '--no-console', 'work.ibc'],
			['--engine=linked', '--cache-dir=temp', 'work.js'],
			['--engine=linked', '--max-heap-mb=3', 'work.js'],
			['--engine=linked', '--max-heap-mb=2046', 'work.js'],
			['--engine=linked', 'work.vib'],
			['--engine=linked', 'session', 'work.ibc'],
			['--engine=linked', 'session', '--json', '-'],
			['--engine=linked', 'check', 'work.ibc'],
		] {
			parse_args(invalid) or { continue }
			assert false, invalid.str()
		}
	} $else {
		parse_args(args) or {
			assert err.msg().contains('ibex_linked')
			return
		}
		assert false, 'linked selection must fail in a standalone build'
	}
}

fn test_linked_dispatch_and_session_reset_without_a_sibling_runtime() ! {
	$if ibex_linked ? {
		bin := os.join_path(@VMODROOT, 'bin')
		dir := expo_temp()!
		defer { os.rmdir_all(dir) or {} }
		output := os.join_path(dir, 'sample.ibc')
		source := 'let n = 0; function tick(): number { return ++n; } function spin() { while (true) {} }'
		build := parse_args(['--engine=linked', 'compile', '-e', source, '-o', output])!
		assert expo_dispatch(build, bin)! == 0
		opts := parse_args(['--engine=linked', '--call=tick', output])!
		assert expo_dispatch(opts, dir)! == 0
		data := os.read_bytes(output)!
		cfg := linked.Config{ fuel: 100 }
		mut worker := LinkedWorker{
			bytes:   data
			config:  cfg
			session: linked.open(data, cfg)!
		}
		defer { worker.session.close() }
		assert worker.session.run()!.ok
		tick := SessionCommand{'call', 'tick'}
		assert json2.decode[expo.Report](worker.reply(tick)!)!.result? == '1'
		assert json2.decode[expo.Report](worker.reply(tick)!)!.result? == '2'
		stop := worker.reply(SessionCommand{'call', 'spin'})!
		assert json2.decode[expo.Report](stop)!.exit_code == 3
		assert json2.decode[expo.Report](worker.reply(SessionCommand{ op: 'reset' })!)!.ok
		assert json2.decode[expo.Report](worker.reply(tick)!)!.result? == '1'
		assert json2.decode[expo.Report](worker.reply(SessionCommand{ op: 'close' })!)!.result? == 'closed'
	}
}

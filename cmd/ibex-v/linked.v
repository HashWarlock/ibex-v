module main

$if ibex_linked ? {
	import linked
	import os
}

$if ibex_linked ? {
	struct LinkedWorker {
		bytes  []u8
		config linked.Config
	mut:
		session linked.Session
	}

	fn (mut worker LinkedWorker) reply(command SessionCommand) !string {
		match command.op {
			'call' { return worker.session.call_json(command.call) }
			'reset' {
				worker.session.close()
				worker.session = linked.open(worker.bytes, worker.config)!
				return worker.session.run_json()
			}
			'close' { return render_json(success('closed'), Options{}) }
			else { return error('unknown op') }
		}
	}

	fn linked_run(opts Options, file string) !int {
		bytes := if file == '' { []u8{} } else { os.read_bytes(file)! }
		cfg := linked.Config{
			call:        opts.config.call
			fuel:        opts.config.fuel
			seed:        opts.config.seed
			now_ms:      opts.config.now_ms
			timeout_ms:  opts.config.timeout_ms
			max_heap_mb: opts.config.max_heap_mb
			describe:    opts.describe
		}
		session := linked.open(bytes, cfg) or {
			report := initialization_failure(err)
			emit(report, opts)
			return report.exit_code
		}
		mut worker := LinkedWorker{ bytes: bytes, config: cfg, session: session }
		defer { worker.session.close() }
		if opts.command == 'describe' {
			println(worker.session.describe(opts.json)!)
			return 0
		}
		if opts.json {
			println(worker.session.run_json()!)
			flush_stdout()
			status := worker.session.last_exit_code()
			if status == 0 && opts.command == 'session' {
				return serve_commands(mut worker, opts)
			}
			return status
		}
		report := worker.session.run()!
		for line in report.logs {
			if line.level in ['warn', 'error'] {
				eprintln(line.message)
			} else {
				println(line.message)
			}
		}
		if report.logs_truncated { eprintln('ibex-v: console output truncated') }
		if opts.describe && report.ok { println(worker.session.describe(false)!) }
		if report.ok && opts.print_result { println(report.result or { 'undefined' }) }
		if detail := report.error {
			eprintln(if detail.stack != '' { detail.stack } else { report.diagnostic() })
		}
		for reason in report.unhandled_rejections {
			eprintln('uncaught rejection: ${reason.stack}')
		}
		if report.unhandled_rejections_overflow > 0 {
			eprintln('${report.unhandled_rejections_overflow} more unhandled promise rejections')
		}
		if opts.print_fuel { eprintln('fuel_spent=${report.fuel_spent}') }
		return report.exit_code
	}
}

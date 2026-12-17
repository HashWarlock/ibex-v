module main

import ibex
import json2
import os

fn test_help_version_and_defaults() ! {
	assert dispatch(parse_args([]string{})!)!.result == usage
	assert dispatch(parse_args(['--help'])!)!.result == usage
	assert dispatch(parse_args(['--version'])!)!.result == '0.6.0'
	opts := parse_args(['-'])!
	assert opts.command == 'run'
	assert opts.input == '-'
	assert opts.config == ibex.Config{}
}

fn test_parse_options_and_limits() ! {
	opts := parse_args(['--seed=18446744073709551615', '--fuel', '0', '--now-ms', '-10', '--json',
		'run', '--no-console', '--timeout-ms=5', '--print-fuel', '--max-heap-mb=2047', '--call',
		'go', '-e', 'function go() {}'])!
	assert opts.config.seed == max_u64
	assert opts.config.fuel == 0
	assert opts.config.now_ms == -10
	assert opts.config.timeout_ms == 5
	assert opts.config.max_heap_mb == 2047
	assert opts.config.call == 'go'
	assert !opts.config.allow_console
	assert opts.json && opts.inline && opts.print_fuel
}

fn test_reject_invalid_commands_and_overflow() {
	for args in [
		['--unknown'],
		['run'],
		['compile', 'foo.js'],
		['compile', 'foo.ts', '-o', 'foo.ibc'],
		['compile', 'in.vib', '-o', 'out.vib'],
		['-o', 'out.vib', 'in.ts'],
		['file.ibc'],
		['one.js', '-e', '0'],
		['-e', '1', '-e', '2'],
		['--fuel=-1', '-'],
		['--timeout-ms=-1', '-'],
		['--seed=18446744073709551616', '-'],
		['--now-ms=9223372036854775808', '-'],
		['--fuel=1.1', '-'],
		['--max-heap-mb', '0', '-'],
		['--max-heap-mb', '2048', '-'],
		['-', '--call'],
		['--json', '--fuel=', '-'],
		['--call', '--json', '-'],
	] {
		parse_args(args) or {
			assert err.msg() != ''
			continue
		}
		assert false, args.str()
	}
}

fn test_compile_file_and_run_verified_bytecode() ! {
	dir := os.join_path(os.temp_dir(), 'ibex-v-cli-' + os.getpid().str())
	os.mkdir(dir)!
	defer { os.rmdir_all(dir) or {} }
	input := os.join_path(dir, 'a.ts')
	output := os.join_path(dir, 'a.vib')
	os.write_file(input, 'const a: number = 21; a * 2;')!
	assert dispatch(parse_args(['compile', input, '-o', output])!)!.result == output
	assert dispatch(parse_args(['check', output])!)!.result == 'ok'
	dis := dispatch(parse_args(['disassemble', output])!)!.result
	assert dis.contains('VIB') && dis.contains('binary') && dis.contains('L1')
	assert dispatch(parse_args([output])!)!.result == '42'
	os.write_file(output, 'bad')!
	dispatch(parse_args([output])!) or {
		assert err.msg().contains('VIB')
		return
	}
	assert false
}

fn test_execute_and_json_reports() ! {
	opts := parse_args(['--json', '--call=go', '--now-ms=42', '-e',
		'function go(){console.log("line\\nfeed"); return Date.now();}'])!
	report := dispatch(opts)!
	assert report.ok && report.result == '42'
	assert report.logs == ['line\nfeed']
	wire := render_json(report, opts)
	assert !wire.contains('\n')
	payload := json2.decode[JsonReport](wire)!
	assert payload.ok && payload.exit_code == 0
	assert payload.fuel_spent > 0
	assert payload.error == none
	assert payload.logs[0].message == report.logs[0]
	assert payload.logs[0].level == 'log'
	assert wire.contains('"exitCode":0') && wire.contains('"fuelSpent":')
	assert wire.contains('"error":null')
}

fn test_failures_and_capabilities() ! {
	opts := parse_args(['--describe', '--no-console', '--json'])!
	desc := render_json(dispatch(opts)!, opts)
	assert desc.contains('"console":false')
	assert dispatch(parse_args(['check', '-e', 'throw "oops"'])!)!.ok
	assert dispatch(parse_args(['-e', 'throw "oops"'])!)!.exit_code == 1
	assert dispatch(parse_args(['--fuel=0', '-e', '1'])!)!.exit_code == 3
	denied := dispatch(parse_args(['--no-console', '-e', 'console.log(42)'])!)!
	assert denied.exit_code == 6
	assert render_json(denied, opts).contains('"kind":"cap_denied"')
	invalid := render_json(failure('bad "input"'), opts)
	payload := json2.decode[JsonReport](invalid)!
	assert !payload.ok && payload.exit_code == 2
	assert payload.result == none
	assert payload.error?.message == 'bad "input"'
}

fn test_console_severity_survives_failure() ! {
	opts := parse_args(['--json', '-e', 'console.warn("low"); console.error("empty"); throw 1;'])!
	report := dispatch(opts)!
	payload := json2.decode[JsonReport](render_json(report, opts))!
	assert !payload.ok
	assert payload.logs.map(it.level) == ['warn', 'error']
}

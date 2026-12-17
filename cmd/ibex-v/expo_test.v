module main

import os

fn test_engine_selection() ! {
	assert parse_args(['code.ts'])!.engine == 'v'
	assert parse_args(['--engine=v', 'code.vib'])!.engine == 'v'
	assert parse_args(['--engine', 'expo', 'code.tsx'])!.engine == 'expo'
	assert parse_args(['--engine=expo', '--check', '-'])!.command == 'check'
	assert parse_args(['compile', '--engine=expo', '-e', '1', '-o', 'x.ibc'])!.output == 'x.ibc'
	assert parse_args(['--engine=expo', 'run', 'code.ibc'])!.command == 'run'
	for args in [
		['--engine=unknown', 'a.js'],
		['--engine=expo', '--engine=v', 'a.js'],
		['--engine=expo', '--no-console', 'a.js'],
		['--engine=expo', '--max-heap-mb=3', 'a.js'],
		['--engine=expo', '--max-heap-mb=2046', 'a.js'],
		['--engine=expo', 'a.vib'],
		['--engine=expo', 'a.ibx.ts'],
		['--engine=v', 'a.ibc'],
		['--engine=v', 'a.tsx'],
		['--engine=expo', '--check', 'a.ibc'],
		['--engine=expo', 'disassemble', 'a.ibc'],
		['--engine=expo', 'compile', 'a.ts', '-o', 'a.vib'],
		['--check', '--call=x', 'a.ts'],
		['--check', 'run', 'a.ts'],
		['--check', '--timeout-ms=0', 'a.ts'],
	] {
		parse_args(args) or { continue }
		assert false, args.str()
	}
}

fn test_expo_runner_argv_is_literal() ! {
	opts := parse_args(['--engine=expo', '--json', '--print-result', '--print-fuel', '--call',
		'fn; x', '--seed=7', '--now-ms=-22', '--timeout-ms=150', '--fuel=12', '--max-heap-mb=16',
		'a.ibc'])!
	assert expo_runtime_args(opts, 'a b.ibc') == ['--fuel', '12', '--seed', '7', '--now-ms', '-22',
		'--max-heap-mb', '16', '--timeout-ms', '150', '--call', 'fn; x', '--json', '--print-fuel',
		'--print-result', '--', 'a b.ibc']
	assert '--timeout-ms' !in expo_runtime_args(Options{}, 'a.ibc')
}

fn test_expo_missing_sibling_fails_closed() ! {
	dir := expo_temp()!
	defer { os.rmdir_all(dir) or {} }
	$if !windows {
		assert os.stat(dir)!.mode & 0o077 == 0
	}
	opts := parse_args(['--engine=expo', '--describe'])!
	expo_dispatch(opts, dir) or {
		assert err.msg().contains('ibex3')
		return
	}
	assert false
}

fn test_expo_compiler_and_runner_when_installed() ! {
	bin := os.join_path(@VMODROOT, 'bin')
	if !os.is_file(os.join_path(bin, 'ibex3c')) || !os.is_file(os.join_path(bin, 'ibex3')) {
		return
	}
	dir := expo_temp()!
	defer { os.rmdir_all(dir) or {} }
	output := os.join_path(dir, 'a file; b.ibc')
	opts := parse_args(['--engine', 'expo', '--call', 'answer', '--now-ms', '42', '-e',
		'function answer(): number { if (Date.now() !== 42) throw "bad clock"; return 42; }'])!
	expo_compile(opts, bin, dir, output)!
	assert os.file_size(output) > 0
	assert expo_run(opts, bin, output)! == 0
	bad := parse_args(['--engine=expo', 'check', '-e', 'const n: number = ;'])!
	expo_compile(bad, bin, dir, output) or {
		assert err.msg().contains('<eval>.ts')
		return
	}
	assert false
}

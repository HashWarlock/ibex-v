module main

import crypto.rand
import os

// Resolve only sibling tools, even if the caller's PATH contains other versions.
fn expo_process(bin string, name string) !&os.Process {
	filename := $if windows { name + '.exe' } $else { name }
	path := os.join_path(bin, filename)
	if !os.is_file(path) || !os.is_executable(path) {
		return error('missing executable ${path}. Install the Expo tools alongside ibex-v')
	}
	mut child := os.new_process(path)
	mut env := os.environ()
	env['IBEX3_FEEDBACK'] = 'off'
	child.set_environment(env)
	return child
}

fn expo_temp() !string {
	id := rand.bytes(16)!
	dir := os.join_path(os.abs_path(os.temp_dir()), 'ibex-v-' + id.hex())
	os.mkdir(dir, mode: 0o700)!
	return dir
}

fn expo_check_file(path string, limit int) ! {
	info := os.stat(path) or { return error('cannot read ${path}: ${err}') }
	if info.get_mode().typ != .regular { return error('expected a regular file: ${path}') }
	if info.size > u64(limit * 1024 * 1024) { return error('input exceeds ${limit} MiB') }
}

// ibex3c uses its single-source compiler for stdin, and its module resolver
// for files. Preserve the distinction for inline code and piped input.
fn expo_compile(opts Options, bin string, dir string, output string) !string {
	mut child := expo_process(bin, 'ibex3c')!
	defer { child.close() }
	mut args := ['--max-source-mb', '16']
	if opts.inline || opts.input == '-' {
		source := if opts.inline { opts.input.bytes() } else { read_input('-')! }
		if source.len > max_input { return error('input exceeds 16 MiB') }
		path := os.join_path(dir, 'input.ts')
		os.write_file_array(path, source)!
		child.set_stdin_path(path)
		filename := if opts.inline { '<eval>.ts' } else { '<stdin>.ts' }
		args << ['-', '--typescript', '--filename', filename]
	} else {
		expo_check_file(opts.input, 16)!
		args << os.abs_path(opts.input)
	}
	match opts.command {
		'disassemble' { args << '--disasm' }
		else { args << ['-o', output] }
	}
	child.set_args(args)
	child.set_redirect_stdio_merged()
	child.run()
	// Drain diagnostics before waiting so a large compiler error cannot
	// fill the pipe and block the child.
	text := child.stdout_slurp().trim_right('\r\n')
	child.wait()
	if child.code != 0 {
		return error(if text == '' { 'ibex3c failed (${child.code})' } else { text })
	}
	return text
}

fn expo_runtime_args(opts Options, file string) []string {
	cfg := opts.config
	mut args := ['--fuel', cfg.fuel.str(), '--seed', cfg.seed.str(), '--now-ms', cfg.now_ms.str(),
		'--max-heap-mb', cfg.max_heap_mb.str()]
	if cfg.timeout_ms > 0 { args << ['--timeout-ms', cfg.timeout_ms.str()] }
	if cfg.call != '' { args << ['--call', cfg.call] }
	if opts.json { args << '--json' }
	if opts.describe { args << '--describe' }
	if opts.print_fuel { args << '--print-fuel' }
	if opts.print_result { args << '--print-result' }
	if file != '' { args << ['--', file] }
	return args
}

// Inherit stdout and stderr for the runtime. This preserves its JSON report,
// stack frames, log levels, exit code and real-time console behavior.
fn expo_run(opts Options, bin string, file string) !int {
	if opts.engine == 'linked' {
		$if ibex_linked ? {
			return linked_run(opts, file)
		} $else {
			return error('linked engine unavailable. Rebuild with -d ibex_linked')
		}
	}
	mut child := expo_process(bin, 'ibex3')!
	defer { child.close() }
	child.set_args(expo_runtime_args(opts, file))
	child.wait()
	if child.code < 0 || child.code > 6 { return error('ibex3 failed (${child.code})') }
	return child.code
}

fn expo_dispatch(opts Options, bin string) !int {
	if opts.command == 'describe' { return expo_run(opts, bin, '') }
	if !opts.inline && opts.input.ends_with('.ibc') {
		expo_check_file(opts.input, 64)!
		return expo_run(opts, bin, os.abs_path(opts.input))
	}
	dir := expo_temp()!
	defer { os.rmdir_all(dir) or { eprintln('could not remove temporary directory ${dir}: ${err}') } }
	output := if opts.command == 'compile' {
		os.abs_path(opts.output)
	} else {
		os.join_path(dir, 'program.ibc')
	}
	listing := expo_compile(opts, bin, dir, output)!
	match opts.command {
		'check' { emit(success('ok'), opts) }
		'disassemble' { emit(success(listing), opts) }
		'compile' { emit(success(opts.output), opts) }
		else { return expo_run(opts, bin, output) }
	}
	return 0
}

module main

import encoding.utf8
import ibex
import json2
import os
import strconv
import strings

const version = '0.6.0'
const max_input = 16 * 1024 * 1024
const usage = 'Usage: ibex-v [run | check | disassemble] [options] INPUT
       ibex-v session --json [options] (FILE | -e CODE)
       ibex-v compile INPUT -o program.vib
       ibex-v --engine expo compile INPUT -o program.ibc
       ibex-v --describe | --help | --version

INPUT is a .ts or .js file, - for stdin, -e CODE, or matching bytecode.
check (also --check) verifies without execution. compile requires source.
Expo file compilation resolves imports. Use trusted local files only.

  --engine v         Built-in V compiler and interpreter, .vib (default)
  --engine expo      Sibling ibex3c and ibex3, .ibc and .tsx support
  --engine linked    In-process Expo VM, ibex3c for source (build with -d ibex_linked)
  --json             Write one JSON report per operation, including errors
  --cache-dir DIR    Reuse compiled V source in run or session
  --print-result     Print the final expression or function result
  --print-fuel       Write fuel_spent to stderr
  --fuel N           Engine-specific execution budget (default 1000000)
  --timeout-ms N     Execution deadline in milliseconds (0 disables)
  --max-heap-mb N    VM budget in MiB (default 32, V 1..2047, Expo 4..2045)
  --now-ms N         Fixed clock timestamp (default 0)
  --seed N           Deterministic random seed (default 1)
  --call NAME        Invoke a global function after module initialization
  --no-console       Deny console access (V only)
  --describe         Show the granted capabilities

session loads source or bytecode with v or linked and reads one JSON command per stdin line
  {"op":"call","call":"name"}   {"op":"reset"}   {"op":"close"}'

struct Options {
mut:
	engine        string = 'v'
	command       string = 'run'
	input         string
	inline        bool
	output        string
	cache_dir     string
	json          bool
	print_result  bool
	print_fuel    bool
	describe      bool
	replay_worker bool
	mcp_session   bool
	config        ibex.Config
}

fn (mut opts Options) set_input(value string, inline bool) ! {
	if opts.inline || opts.input != '' || (!inline && value == '') {
		return error('expected exactly one input')
	}
	opts.inline = inline
	opts.input = value
}

fn (mut opts Options) set_value(opt string, value string) ! {
	if value == '' && opt != '-e' { return error('missing value for ${opt}') }
	match opt {
		'--engine' {
			if value !in ['v', 'expo', 'linked'] {
				return error('--engine must be v, expo or linked')
			}
			$if !ibex_linked ? {
				if value == 'linked' {
					return error('linked engine unavailable. Rebuild with -d ibex_linked')
				}
			}
			opts.engine = value
		}
		'-e' { opts.set_input(value, true)! }
		'--cache-dir' {
			if value.starts_with('-') || value.trim_space() == '' {
				return error('expected a directory path for --cache-dir')
			}
			opts.cache_dir = value
		}
		'-o' {
			if opts.output != '' { return error('expected one output file') }
			opts.output = value
		}
		'--call' {
			if value.starts_with('-') || value.trim_space() == '' {
				return error('expected a global function name for --call')
			}
			opts.config.call = value
		}
		'--now-ms' {
			// parse_int saturates on overflow. Request strict range checking.
			if value.contains('_') { return error('invalid ${opt}') }
			opts.config.now_ms = strconv.common_parse_int(value, 10, 64, true, true) or {
				return error('invalid signed integer for ${opt}')
			}
		}
		else {
			n := strconv.parse_uint(value, 10, 64) or {
				return error('invalid unsigned integer for ${opt}')
			}
			match opt {
				'--fuel' { opts.config.fuel = n }
				'--seed' { opts.config.seed = n }
				'--timeout-ms' {
					if n > u64(max_i64) { return error('invalid ${opt}') }
					opts.config.timeout_ms = i64(n)
				}
				else {
					if n < 1 || n > 2047 { return error('--max-heap-mb must be 1..2047') }
					opts.config.max_heap_mb = int(n)
				}
			}
		}
	}
}

fn parse_args(args []string) !Options {
	mut opts := Options{}
	if args.len == 0 {
		opts.command = 'help'
		return opts
	}
	mut command_seen := false
	mut flags := map[string]bool{}
	mut i := 0
	for i < args.len {
		arg := args[i]
		i++
		if arg.starts_with('-') && arg != '-' {
			flag := arg.before('=')
			if flag in flags { return error('duplicate option ${flag}') }
			flags[flag] = true
		}
		match arg {
			'run', 'session', 'compile', 'check', '--check', 'disassemble', '--help', '-h',
			'--version' {
				if command_seen { return error('expected one command') }
				command_seen = true
				opts.command = match arg {
					'-h', '--help' { 'help' }
					'--version' { 'version' }
					'--check' { 'check' }
					else { arg }
				}
			}
			'--json' { opts.json = true }
			'--mcp-worker' { opts.replay_worker = true }
			'--mcp-session' { opts.mcp_session = true }
			'--print-result' { opts.print_result = true }
			'--print-fuel' { opts.print_fuel = true }
			'--no-console' { opts.config.allow_console = false }
			'--describe' { opts.describe = true }
			else {
				if arg == '-' || !arg.starts_with('-') {
					opts.set_input(arg, false)!
					continue
				}
				opt := arg.before('=')
				if opt !in ['-e', '-o', '--engine', '--cache-dir', '--fuel', '--timeout-ms',
					'--max-heap-mb', '--now-ms', '--seed', '--call'] {
					return error('unknown option ${arg} (see --help)')
				}
				if arg.contains('=') {
					opts.set_value(opt, arg[opt.len + 1..])!
				} else if i < args.len {
					opts.set_value(opt, args[i])!
					i++
				} else {
					return error('missing value for ${opt}')
				}
			}
		}
	}
	expo := opts.engine in ['expo', 'linked']
	bytecode_ext := if expo { '.ibc' } else { '.vib' }
	if opts.replay_worker { validate_replay(opts)! }
	if opts.mcp_session {
		if opts.replay_worker || opts.command != 'session' || opts.engine != 'v'
			|| opts.input != 'program.vib' {
			return error('invalid private session options')
		}
		validate_replay(Options{ ...opts, command: 'run' })!
	}
	if opts.command == 'session' {
		if opts.engine == 'expo' { return error('session requires --engine v or linked') }
		if !opts.json { return error('session requires --json') }
		if !opts.inline && opts.input == '-' {
			return error('session reserves stdin for commands. Supply a file or -e CODE')
		}
		for flag in ['--call', '--print-result', '--print-fuel', '--describe'] {
			if flag in flags { return error('${flag} conflicts with session') }
		}
	}
	if expo && !opts.config.allow_console {
		return error('--no-console requires --engine v')
	}
	// The pinned Expo heap rounds up to 4 MiB. Its two semispaces plus
	// nursery and template must also fit inside a 32-bit offset space.
	if expo && (opts.config.max_heap_mb < 4 || opts.config.max_heap_mb > 2045) {
		return error('--engine ${opts.engine} requires --max-heap-mb in 4..2045')
	}
	if opts.command == 'compile' {
		if !opts.output.ends_with(bytecode_ext) {
			return error('compile requires -o OUTPUT${bytecode_ext}')
		}
		if !opts.inline && opts.input.ends_with(bytecode_ext) {
			return error('compile requires source')
		}
	} else if opts.output != '' {
		return error('-o requires compile')
	}
	if opts.command in ['help', 'version'] {
		if opts.inline || opts.input != '' {
			return error('unexpected input for --${opts.command}')
		}
	} else if !opts.inline && opts.input == '' {
		if opts.describe && opts.command == 'run' {
			opts.command = 'describe'
		} else {
			return error('missing input (see --help)')
		}
	} else if !opts.inline && opts.input != '-' {
		ext := os.file_ext(opts.input)
		if expo && opts.input.ends_with('.ibx.ts') {
			return error('use ibex3c directly for native .ibx.ts programs')
		}
		if ext !in ['.ts', '.js', bytecode_ext] && !(expo && ext in ['.tsx', '.jsx', '.mjs', '.cjs',
			'.mts', '.cts']) {
			return error('unsupported input ${opts.input} for --engine ${opts.engine} (bytecode ${bytecode_ext})')
		}
		if expo && ext == '.ibc' && opts.command !in ['run', 'session'] {
			return error('Expo ${opts.command} requires source')
		}
	}
	if opts.cache_dir != '' && (expo || opts.command !in ['run', 'session'] || (!opts.inline && opts.input.ends_with('.vib'))) {
		return error('--cache-dir requires V source with run or session')
	}
	if opts.command !in ['run', 'session'] {
		for flag in ['--fuel', '--now-ms', '--timeout-ms', '--max-heap-mb', '--seed', '--call',
			'--print-result', '--print-fuel', '--no-console', '--describe'] {
			if flag in flags && !(opts.command == 'describe' && flag in ['--no-console', '--describe']) {
				return error('${flag} requires a program to run')
			}
		}
	}
	return opts
}

fn read_input(path string) ![]u8 {
	mut file := if path == '-' { os.stdin() } else { os.open(path)! }
	defer {
		if path != '-' { file.close() }
	}
	mut data := []u8{}
	// Most source files and VIBs fit on one page. A short read alone is
	// insufficient for pipes, so return early only on a confirmed EOF.
	mut buf := []u8{len: 4096}
	for {
		n := file.read(mut buf) or {
			if err is os.Eof { break }
			return err
		}
		if data.len + n > max_input { return error('input exceeds 16 MiB') }
		if data.len == 0 && file.eof() { return buf[..n] }
		data << buf[..n]
		if file.eof() { break }
		if buf.len == 4096 { buf = []u8{len: 64 * 1024} }
	}
	return data
}

fn load_program(opts Options) !ibex.Program {
	mut source := opts.input
	mut filename := '<eval>'
	if !opts.inline {
		bytes := read_input(opts.input)!
		if opts.input.ends_with('.vib') { return ibex.decode(bytes) }
		filename = if opts.input == '-' { '<stdin>' } else { opts.input }
		source = bytes.bytestr()
	}
	if source.len > max_input { return error('input exceeds 16 MiB') }
	if !utf8.validate_str(source) { return error('expected UTF-8 source') }
	program := if !opts.inline && opts.input != '-' && (source.contains('import') || source.contains('export')) {
		local_module_program(opts.cache_dir, source, filename)!
	} else {
		cached_program(opts.cache_dir, source, filename)!
	}
	// encode and execute verify the program at their own API boundaries.
	if opts.command in ['check', 'disassemble'] {
		ibex.verify(program)!
	}
	return program
}

fn disassemble(program ibex.Program) string {
	mut out := strings.new_builder(512)
	out.write_string('VIB ${json2.encode(program.source)}')
	for i, f in program.functions {
		out.write_string('\nfunction ${i} ${json2.encode(f.name)} ${json2.encode(f.params)}')
		for pc, ins in f.code {
			operand := match ins.op {
				.jump, .jump_true, .jump_false, .try_begin, .try_finally, .closure, .call,
				.call_method,
				.array_new,
				.object_new {
					' ${ins.a}'
				}
				.number, .text, .lookup, .store, .bind, .constant, .unary, .binary {
					' ${json2.encode(ins.s)}'
				}
				else { '' }
			}
			out.write_string('\n  ${pc:6}  L${ins.line}  ${ins.op}${operand}')
		}
	}
	return out.str()
}

fn success(result string) ibex.Report {
	return ibex.Report{ ok: true, result: result }
}

fn dispatch(opts Options) !ibex.Report {
	match opts.command {
		'help' { return success(usage) }
		'version' { return success(version) }
		'describe' { return success('') }
		else {}
	}
	if opts.command == 'run' && !opts.inline && opts.input.ends_with('.vib') {
		return ibex.execute_bytecode(read_input(opts.input)!, opts.config)
	}
	program := load_program(opts)!
	match opts.command {
		'compile' {
			bytes := ibex.encode(program)!
			os.write_file_array(opts.output, bytes)!
			return success(opts.output)
		}
		'check' { return success('ok') }
		'disassemble' { return success(disassemble(program)) }
		else { return ibex.execute(program, opts.config) }
	}
}

struct LogEntry {
	level   string = 'log'
	message string
}

struct Failure {
	kind    string
	message string
}

struct Realm {
	console    bool
	filesystem bool
	network    bool
}

struct JsonReport {
	ok         bool
	exit_code  int @[json: 'exitCode']
	logs       []LogEntry
	trace      []string
	fuel_spent u64 @[json: 'fuelSpent']
mut:
	result ?string  @[required]
	error  ?Failure @[required]
	realm  ?Realm
}

fn render_json(report ibex.Report, opts Options) string {
	mut logs := []LogEntry{}
	for i, message in report.logs {
		logs << LogEntry{ level: report.log_levels[i] or { 'log' }, message: message }
	}
	mut data := JsonReport{
		ok:         report.ok
		result:     none
		error:      none
		exit_code:  report.exit_code
		logs:       logs
		trace:      report.trace
		fuel_spent: report.fuel_spent
	}
	if report.ok {
		if opts.command != 'describe' { data.result = report.result }
	} else {
		kind := match report.exit_code {
			1 { 'thrown' }
			3 { 'fuel' }
			4 { 'timeout' }
			5 { 'heap' }
			6 { 'cap_denied' }
			else { 'cli' }
		}
		data.error = Failure{kind, report.error}
	}
	if opts.describe { data.realm = Realm{ console: opts.config.allow_console } }
	return json2.encode(data, escape_unicode: true)
}

fn emit(report ibex.Report, opts Options) {
	if opts.json {
		println(render_json(report, opts))
		flush_stdout()
		return
	}
	for line in report.logs { println(line) }
	if opts.describe {
		println('console=${opts.config.allow_console} filesystem=false network=false')
	}
	if !report.ok {
		eprintln(report.error)
		for line in report.trace { eprintln('  ${line}') }
	} else if opts.command != 'describe' && (opts.command != 'run' || opts.print_result) {
		println(report.result)
	}
	if opts.print_fuel { eprintln('fuel_spent=${report.fuel_spent}') }
}

fn failure(message string) ibex.Report {
	return ibex.Report{ exit_code: 2, error: message }
}

fn main() {
	args := os.args[1..]
	opts := parse_args(args) or {
		emit(failure(err.msg()), Options{ json: '--json' in args })
		exit(2)
	}
	if opts.replay_worker {
		code := serve_replay(opts) or {
			emit(failure(err.msg()), opts)
			exit(2)
		}
		if code != 0 { exit(code) }
		return
	}
	if opts.command == 'session' && opts.engine == 'v' {
		code := serve_session(opts) or {
			emit(failure(err.msg()), opts)
			exit(2)
		}
		if code != 0 { exit(code) }
		return
	}
	if opts.engine in ['expo', 'linked'] && opts.command !in ['help', 'version'] {
		code := expo_dispatch(opts, os.dir(os.executable())) or {
			emit(failure(err.msg()), Options{ json: opts.json })
			exit(2)
		}
		if code != 0 { exit(code) }
		return
	}
	report := dispatch(opts) or { failure(err.msg()) }
	emit(report, opts)
	if !report.ok { exit(report.exit_code) }
}

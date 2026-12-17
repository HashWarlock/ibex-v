module expo

import crypto.rand
import json2
import os

// Client launches the selected ibex-v binary for each request.
pub struct Client {
	executable string
}

pub struct Config {
pub:
	call        string
	fuel        u64 = 1_000_000
	timeout_ms  i64
	max_heap_mb int = 32
	now_ms      i64
	seed        u64 = 1
}

pub struct LogEntry {
pub:
	level   string
	message string
}

pub struct Frame {
pub:
	function string @[json: 'fn']
	file     string
	line     int
	col      int
}

pub struct Failure {
pub:
	kind    string
	reason  string
	summary string
	message ?string
	stack   string
	frames  []Frame
}

pub struct Heap {
pub:
	charged_bytes  u64 @[json: 'chargedBytes']
	max_heap_bytes u64 @[json: 'maxHeapBytes']
	minor_gcs      u64 @[json: 'minorGcs']
	major_gcs      u64 @[json: 'majorGcs']
}

pub struct Report {
pub:
	ok                            bool @[required]
	exit_code                     int  @[json: 'exitCode'; required]
	result                        ?string
	error                         ?Failure
	logs                          []LogEntry
	logs_truncated                bool @[json: 'logsTruncated']
	fuel_spent                    u64  @[json: 'fuelSpent']
	boot_ms                       f64  @[json: 'bootMs']
	heap                          ?Heap
	unhandled_rejections          []Failure @[json: 'unhandledRejections']
	unhandled_rejections_overflow u64       @[json: 'unhandledRejectionsOverflow']
}

// diagnostic returns the message for a failed command or an empty string on success.
pub fn (r Report) diagnostic() string {
	if r.ok { return '' }
	if failure := r.error {
		if message := failure.message { return message }
		if failure.summary != '' { return failure.summary }
		return failure.kind
	}
	return 'ibex-v exited with status ${r.exit_code}'
}

// client resolves a path to ibex-v once. It never searches PATH or changes engines.
pub fn client(executable string) !Client {
	if executable == '' || executable.contains_u8(0) {
		return error('expected an ibex-v executable path')
	}
	path := os.abs_path(executable)
	if !os.is_file(path) || !os.is_executable(path) { return error('missing executable ${path}') }
	return Client{ executable: path }
}

// run compiles a single JS/TS source string and executes it in a fresh Expo VM.
pub fn (c Client) run(source string, config Config) !Report {
	return c.request(.run, source.bytes(), config)!.report
}

// compile returns a verified .ibc artifact. Diagnostic failures are V errors.
pub fn (c Client) compile(source string) ![]u8 {
	return c.request(.compile, source.bytes(), Config{})!.bytecode
}

// execute runs a previously compiled .ibc buffer in a fresh Expo VM.
pub fn (c Client) execute(bytecode []u8, config Config) !Report {
	return c.request(.execute, bytecode, config)!.report
}

enum Action {
	run
	compile
	execute
}

struct Reply {
	report   Report
	bytecode []u8
}

const max_bytecode = 64 * 1024 * 1024

fn (c Client) request(action Action, input []u8, config Config) !Reply {
	if c.executable == '' { return error('initialize the client with expo.client(path)') }
	if config.call.contains_u8(0) { return error('invalid call name') }
	if action == .execute && input.len > max_bytecode { return error('bytecode exceeds 64 MiB') }
	if action != .execute && input.len > 16 * 1024 * 1024 { return error('source exceeds 16 MiB') }
	id := rand.bytes(16)!
	dir := os.join_path(os.abs_path(os.temp_dir()), 'ibex-expo-' + id.hex())
	os.mkdir(dir, mode: 0o700)!
	defer { os.rmdir_all(dir) or { eprintln('could not remove ${dir}: ${err}') } }
	artifact := os.join_path(dir, 'module.ibc')
	mut child := os.new_process(c.executable)
	defer { child.close() }
	mut args := ['--engine', 'expo', '--json']
	if action == .compile {
		args << ['compile', '-o', artifact]
	} else {
		args << ['run', '--fuel', config.fuel.str(), '--timeout-ms', config.timeout_ms.str(),
			'--max-heap-mb', config.max_heap_mb.str(), '--seed', config.seed.str(), '--now-ms',
			config.now_ms.str()]
		if config.call != '' { args << ['--call', config.call] }
	}
	if action == .execute {
		os.write_file_array(artifact, input)!
		args << artifact
	} else {
		// stdin selects the single-source compiler without a file resolver.
		path := os.join_path(dir, 'input.ts')
		os.write_file_array(path, input)!
		child.set_stdin_path(path)
		args << '-'
	}
	child.set_args(args)
	child.set_redirect_stdio_merged()
	child.run()
	text := child.stdout_slurp()
	child.wait()
	report := json2.decode[Report](text) or { return error('invalid ibex-v report (status ${child.code}): ${err}') }
	if report.exit_code != child.code || report.ok != (child.code == 0) {
		return error('inconsistent ibex-v response status')
	}
	if action != .compile { return Reply{ report: report } }
	if !report.ok { return error(report.diagnostic()) }
	if os.file_size(artifact) > max_bytecode { return error('compiled bytecode exceeds 64 MiB') }
	return Reply{ report: report, bytecode: os.read_bytes(artifact)! }
}

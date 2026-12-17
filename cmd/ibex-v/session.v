module main

import encoding.utf8
import ibex
import json2
import os

const max_command_bytes = 4096

struct SessionCommand {
	op   string
	call string
}

fn parse_command(line string) !SessionCommand {
	// Canonical JSONL emitted by the MCP client. A valid ASCII identifier
	// excludes quotes, escapes, separators and any non-UTF-8 bytes. Other
	// spellings, including JSON escapes, go through the strict decoder.
	prefix := '{"op":"call","call":"'
	end := '"}\n'
	if line.len > prefix.len + end.len && line.starts_with(prefix) && line.ends_with(end) {
		name := line[prefix.len..line.len - end.len]
		if valid_call_name(name) { return SessionCommand{'call', name} }
	}
	if !utf8.validate_str(line) { return error('expected a UTF-8 command') }
	fields := json2.decode[map[string]string](line, strict: true) or {
		return error('expected a JSON object with string fields')
	}
	// Every allowed key and value is an identifier. Counting separators
	// detects duplicate keys that the JSON map decoder otherwise merges.
	if fields.len != line.count(':') { return error('invalid or duplicate command fields') }
	op := fields['op'] or { return error('missing op') }
	if op in ['close', 'reset'] && fields.len == 1 {
		return SessionCommand{ op: op }
	}
	if op != 'call' || fields.len != 2 { return error('expected call, reset or close') }
	name := fields['call'] or { return error('missing call name') }
	if name.len < 1 || name.len > 128 { return error('expected a call name of 1 to 128 bytes') }
	if !valid_call_name(name) { return error('expected an ASCII identifier for call') }
	return SessionCommand{ op: op, call: name }
}

fn valid_call_name(name string) bool {
	if name.len < 1 || name.len > 128 { return false }
	for i, c in name {
		if !c.is_letter() && c !in [`_`, `$`] && !(i > 0 && c.is_digit()) { return false }
	}
	return true
}

fn initialization_failure(err IError) ibex.Report {
	code := err.code()
	return ibex.Report{ exit_code: if code in [1, 3, 4, 5, 6] { code } else { 2 }, error: err.msg() }
}

struct SessionWorker {
	program ibex.Program
	config  ibex.Config
mut:
	session      ibex.Session
	credit_name  string
	credit_limit int
}

fn (mut worker SessionWorker) handle(command SessionCommand) ibex.Report {
	match command.op {
		'call' { return worker.session.call(command.call, []).report }
		'reset' {
			worker.session = ibex.open_session(worker.program, worker.config, ibex.Host{}) or {
				return initialization_failure(err)
			}
			return worker.session.initial.report
		}
		'close' { return success('closed') }
		else { return failure('unknown op') }
	}
}

fn (mut worker SessionWorker) reply(command SessionCommand) !string {
	report := worker.handle(command)
	if report.ok && report.exit_code == 0 && report.logs.len == 0 && report.trace.len == 0 {
		// Keep the same JSON escaping as the general report writer.
		result := json2.encode(report.result, escape_unicode: true)
		return '{"ok":true,"exitCode":0,"logs":[],"trace":[],"fuelSpent":${report.fuel_spent},"result":${result},"error":null}'
	}
	return render_json(report, Options{})
}

// Read through the newline, including when rejecting an oversized request.
// Return 0 on EOF, -1 for an oversized frame or the byte count otherwise.
fn read_command(input os.File, mut buf []u8) !int {
	n := input.read_bytes_with_newline(mut buf)!
	if n < buf.len || buf[n - 1] == 10 { return n }
	for {
		m := input.read_bytes_with_newline(mut buf)!
		if m == 0 || buf[m - 1] == 10 { break }
	}
	return -1
}

fn serve_session(opts Options) !int {
	program := load_program(opts)!
	session := ibex.open_session(program, opts.config, ibex.Host{}) or {
		report := initialization_failure(err)
		emit(report, opts)
		return report.exit_code
	}
	mut worker := SessionWorker{ program: program, config: opts.config, session: session }
	emit(worker.session.initial.report, opts)
	if opts.mcp_session { return serve_private_session(mut worker) }
	return serve_commands(mut worker, opts)
}

// Both interpreters use the same bounded JSONL request protocol.
fn serve_commands[T](mut worker T, opts Options) !int {
	input := os.stdin()
	mut buf := []u8{len: max_command_bytes + 1}
	for {
		n := read_command(input, mut buf)!
		if n == 0 { break }
		if n < 0 {
			emit(failure('session command exceeds 4096 bytes'), opts)
			continue
		}
		command := parse_command(buf[..n].bytestr()) or {
			emit(failure(err.msg()), opts)
			continue
		}
		reply := worker.reply(command) or {
			emit(initialization_failure(err), opts)
			continue
		}
		println(reply)
		flush_stdout()
		if command.op == 'close' { break }
	}
	return 0
}

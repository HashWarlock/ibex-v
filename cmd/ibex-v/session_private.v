module main

import os

// Only the dedicated V MCP session accepts a decimal count, a space and
// a regular session command. The first response (open) is unchanged.
fn (mut worker SessionWorker) private_reply(line string) !(string, bool) {
	space := line.index(' ') or { return error('missing replay count') }
	if space < 1 || space > 2 || (space == 2 && line[0] == `0`)
		|| !line[0].is_digit() || (space == 2 && !line[1].is_digit()) {
		return error('invalid replay count')
	}
	used := line[..space].int()
	command := parse_command(line[space + 1..])!
	if used > worker.credit_limit || (command.op != 'call' && used != 0) {
		return error('unavailable replay count')
	}
	if used > 0 { worker.session.settle_replays(worker.credit_name, used)! }
	worker.credit_limit = 0
	worker.credit_name = ''
	report := worker.handle(command)
	if report.ok && command.op == 'call' && report.logs.len == 0 && report.trace.len == 0 {
		worker.credit_limit = worker.session.replay_capacity(command.call)
		if worker.credit_limit > 0 { worker.credit_name = command.call }
	}
	return worker.credit_limit.str() + ' ' + render_json(report, Options{}), command.op == 'close'
}

fn serve_private_session(mut worker SessionWorker) !int {
	input := os.stdin()
	mut buf := []u8{len: max_command_bytes + 1}
	for {
		n := read_command(input, mut buf)!
		if n == 0 { break }
		if n < 0 { return error('session command exceeds 4096 bytes') }
		reply, closed := worker.private_reply(buf[..n].bytestr())!
		println(reply)
		flush_stdout()
		if closed { break }
	}
	return 0
}

module main

import ibex
import json2
import math
import os
import strconv
import time

struct Results {
mut:
	elapsed_ns []u64 @[json: 'elapsedNs']
	checksums  []i64
}

fn count(s string, minimum int) !int {
	if s.len == 0 || !s.bytes().all(it.is_digit()) {
		return error('Expected a decimal count, got "${s}"')
	}
	n := strconv.parse_uint(s, 10, 31)!
	if n < minimum { return error('Iterations and rounds must be positive') }
	return int(n)
}

fn benchmark() ! {
	if os.args.len != 5 && !(os.args.len == 6 && os.args[5] == '--no-memo') {
		return error('Usage: embedded PATH ITERATIONS ROUNDS WARMUPS [--no-memo]')
	}
	path := os.args[1]
	iterations := count(os.args[2], 1)!
	rounds := count(os.args[3], 1)!
	warmups := count(os.args[4], 0)!
	program := ibex.compile(os.read_file(path)!, path)!
	// The logical allocation budget spans all calls in this one session.
	mut session := ibex.open_session(program, ibex.Config{ max_heap_mb: 2047, disable_memo: os.args.len == 6 }, ibex.Host{})!
	mut results := Results{}
	args := []ibex.Value{}
	for round := -warmups; round < rounds; round++ {
		mut sum := f64(0)
		start := time.sys_mono_now()
		for _ in 0 .. iterations {
			outcome := session.call('quote', args)
			if !outcome.report.ok {
				return error(outcome.report.error + '\n' + outcome.report.trace.join('\n'))
			}
			if outcome.value.kind != .number { return error('quote() must return a number') }
			sum += outcome.value.n
		}
		elapsed := time.sys_mono_now() - start
		if math.is_nan(sum) || math.abs(sum) > 9007199254740991.0 || sum != math.trunc(sum) {
			return error('Expected a safe integer checksum')
		}
		if round >= 0 {
			results.elapsed_ns << elapsed
			results.checksums << i64(sum)
		}
	}
	println(json2.encode(results))
}

fn main() {
	benchmark() or {
		eprintln(err)
		exit(1)
	}
}

module main

import json2
import linked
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
	if os.args.len != 5 {
		return error('Usage: linked-host PROGRAM.ibc ITERATIONS ROUNDS WARMUPS')
	}
	iterations := count(os.args[2], 1)!
	rounds := count(os.args[3], 1)!
	warmups := count(os.args[4], 0)!
	mut session := linked.open(os.read_bytes(os.args[1])!, linked.Config{
		fuel:        max_u64
		max_heap_mb: 64
	})!
	defer { session.close() }
	initial := session.run()!
	if !initial.ok { return error(initial.diagnostic()) }
	mut results := Results{}
	for round := -warmups; round < rounds; round++ {
		mut sum := f64(0)
		start := time.sys_mono_now()
		for _ in 0 .. iterations {
			sum += session.call_number('quote')!
		}
		elapsed := time.sys_mono_now() - start
		if sum != 5080.0 * f64(iterations) {
			return error('Wrong quote checksum ${sum} in round ${round}')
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

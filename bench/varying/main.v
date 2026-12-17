module main

import ibex
import json2
import os
import strconv
import time

struct Samples {
mut:
	cold_ns     []u64 @[json: 'coldNs']
	first_ns    []u64 @[json: 'firstNs']
	cold_prices []i64 @[json: 'coldPrices']
	hot_ns      []u64 @[json: 'hotNs']
	checksums   []i64
	hot_fuel    []u64 @[json: 'hotFuel']
}

fn open_vm(bytes []u8) !ibex.Session {
	// Fuel resets each call. Allocation accounting is cumulative in one V session.
	return ibex.open_bytecode_session(bytes, ibex.Config{
		fuel:        1_000_000
		max_heap_mb: 2047
	}, ibex.Host{})!
}

fn check_state(mut session ibex.Session) ! {
	result := session.call('basketState', [])
	if !result.report.ok || result.value.kind != .number || result.value.n != 231 {
		return error('Basket changed: ' + result.report.error)
	}
}

fn benchmark() ! {
	if os.args.len != 5 {
		return error('Usage: varying-v FILE.vib TAPE ROUNDS WARMUPS')
	}
	bytes := os.read_bytes(os.args[1])!
	rounds := int(strconv.parse_uint(os.args[3], 10, 30)!)
	warmups := int(strconv.parse_uint(os.args[4], 10, 30)!)
	mut rows := [][]ibex.Value{}
	mut expected := []f64{}
	for line in os.read_lines(os.args[2])! {
		fields := line.fields()
		if fields.len != 4 { return error('Malformed input tape') }
		mut args := []ibex.Value{}
		for field in fields[..3] { args << ibex.num(strconv.atof64(field)!) }
		rows << args
		expected << strconv.atof64(fields[3])!
	}
	if rounds == 0 || rows.len < rounds + warmups {
		return error('Expected at least one input per cold sample')
	}
	mut data := Samples{}
	for i in 0 .. warmups + rounds {
		start := time.sys_mono_now()
		mut session := open_vm(bytes)!
		ready := time.sys_mono_now()
		outcome := session.call('quote', rows[i])
		end := time.sys_mono_now()
		if !outcome.report.ok { return error(outcome.report.error) }
		if outcome.value.kind != .number || outcome.value.n != expected[i] {
			return error('Wrong cold price at ${i}')
		}
		check_state(mut session)!
		if i >= warmups {
			data.cold_ns << end - start
			data.first_ns << end - ready
			data.cold_prices << i64(outcome.value.n)
		}
	}
	mut session := open_vm(bytes)!
	mut results := []f64{len: rows.len}
	for i in 0 .. warmups + rounds {
		mut used := u64(0)
		start := time.sys_mono_now()
		for j, args in rows {
			outcome := session.call('quote', args)
			if !outcome.report.ok { return error(outcome.report.error) }
			if outcome.value.kind != .number { return error('Non-numeric quote') }
			results[j] = outcome.value.n
			used += outcome.report.fuel_spent
		}
		elapsed := time.sys_mono_now() - start
		if results != expected { return error('Wrong hot prices in round ${i}') }
		check_state(mut session)!
		if i >= warmups {
			mut sum := i64(0)
			for price in results { sum += i64(price) }
			data.hot_ns << elapsed
			data.checksums << sum
			data.hot_fuel << used
		}
	}
	println(json2.encode(data))
}

fn main() {
	benchmark() or {
		eprintln(err)
		exit(1)
	}
}

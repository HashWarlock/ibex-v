// In-process adapter for the pinned Expo Ibex bytecode runtime.
module linked

import expo
import json2

#flag -I @VMODROOT/linked
#flag linux -ldl -lpthread -lm -lrt -lutil

$if ibex_linked_shared ? {
	$if !linux {
		$compile_error('ibex_linked_shared requires Linux')
	}
	#include "ibex_linked_dlopen.h"

	fn C.ibex_linked_load() &char
} $else {
	#flag @VMODROOT/bin/libibex_linked.a
	#include "ibex_linked.h"
}

fn C.ibex_linked_open(&u8, uint, u64, u64, u32, i64, u64) u64
fn C.ibex_linked_turn(u64, u32, &u8, uint, &&u8, &uint, &f64) int
fn C.ibex_linked_close(u64)

pub struct Config {
pub:
	call        string
	fuel        u64 = 1_000_000
	timeout_ms  i64
	max_heap_mb int = 32
	now_ms      i64
	seed        u64 = 1
	describe    bool
}

// Sessions are confined to one OS thread. Copies alias the same VM.
pub struct Session {
mut:
	handle u64
	entry  string
	realm  bool
	status int
}

// open copies IBC bytes into a new interpreter. Call run once and defer close.
pub fn open(bytes []u8, cfg Config) !Session {
	if bytes.len > 64 * 1024 * 1024 { return error_with_code('bytecode exceeds 64 MiB', 2) }
	if cfg.max_heap_mb < 4 || cfg.max_heap_mb > 2045 {
		return error_with_code('expected heap size from 4 to 2045 MiB', 2)
	}
	if cfg.timeout_ms < 0 || cfg.call.contains_u8(0) {
		return error_with_code('invalid timeout or call name', 2)
	}
	$if ibex_linked_shared ? {
		problem := C.ibex_linked_load()
		if !isnil(problem) {
			return error_with_code(unsafe { cstring_to_vstring(problem) }, 2)
		}
	}
	handle := C.ibex_linked_open(bytes.data, uint(bytes.len), cfg.fuel, u64(cfg.timeout_ms),
		u32(cfg.max_heap_mb), cfg.now_ms, cfg.seed)
	if handle == 0 { return error_with_code('could not initialize the Expo VM', 5) }
	return Session{ handle: handle, entry: cfg.call, realm: cfg.describe }
}

// close releases the VM and invalidates every copy of the handle.
pub fn (mut s Session) close() {
	if s.handle != 0 {
		C.ibex_linked_close(s.handle)
		s.handle = 0
	}
}

// last_exit_code returns the last report's status on this copy.
pub fn (s Session) last_exit_code() int {
	return s.status
}

fn abi_error(status int) IError {
	message := match status {
		-1 { 'session closed or on a different thread' }
		-2 { 'module already initialized' }
		-3 { 'run the module first' }
		-4 { 'invalid operation or function name' }
		-5 { 'unusable session after a failed operation' }
		-6 { 'expected a numeric result' }
		else { 'internal linked runtime failure' }
	}
	return error_with_code(message, 2)
}

fn (mut s Session) report(op u32, name string) !string {
	if s.handle == 0 { return abi_error(-1) }
	mut data := &u8(unsafe { nil })
	mut n := uint(0)
	mut value := f64(0)
	status := C.ibex_linked_turn(s.handle, op, name.str, uint(name.len), &data, &n, &value)
	if status < 0 { return abi_error(status) }
	s.status = status
	// Copy the borrowed bytes before the next call can replace the Rust buffer.
	return unsafe { tos(data, int(n)).clone() }
}

pub fn (mut s Session) run_json() !string {
	return s.report(if s.realm { u32(3) } else { u32(0) }, s.entry)
}

// describe reports capabilities without running the module.
pub fn (mut s Session) describe(json_output bool) !string {
	return s.report(if json_output { u32(4) } else { u32(5) }, '')
}

pub fn (mut s Session) call_json(name string) !string {
	return s.report(1, name)
}

// run initializes the module and invokes Config.call if supplied, sharing one budget.
pub fn (mut s Session) run() !expo.Report {
	return json2.decode[expo.Report](s.run_json()!)
}

// call invokes a global with no arguments in the existing VM.
pub fn (mut s Session) call(name string) !expo.Report {
	return json2.decode[expo.Report](s.call_json(name)!)
}

// call_number skips successful report serialization and discards console output.
@[inline]
pub fn (mut s Session) call_number(name string) !f64 {
	if s.handle == 0 { return abi_error(-1) }
	mut data := &u8(unsafe { nil })
	mut n := uint(0)
	mut value := f64(0)
	status := C.ibex_linked_turn(s.handle, 2, name.str, uint(name.len), &data, &n, &value)
	if status < 0 { return abi_error(status) }
	s.status = status
	if status != 0 {
		return number_error(data, n, status)
	}
	return value
}

@[noinline]
fn number_error(data &u8, n uint, status int) IError {
	report := json2.decode[expo.Report](unsafe { tos(data, int(n)).clone() }) or { return err }
	return error_with_code(report.diagnostic(), status)
}

module netagent

import json2
import os
import rand
import time

// Operator-selected write adapters. The caller supplies the request and its
// separate approval to Agent.apply_change. No request chooses an adapter.
pub struct StateTransport {
	path string
}

pub struct ChangeSocketTransport {
	path string
}

struct StateValue {
	target   string
	contract string
	intent   string
	port     string
	value    string
}

struct ControlState {
	schema string
	values []StateValue
	used   []string
}

struct ChangeFrame {
	op   string
	plan ChangePlan
}

const state_limit = 1024 * 1024

fn decode_control_state(text string) !ControlState {
	root := parse_object(text)!
	registry_fields[ControlState](root, 'control state')!
	data := json2.decode[ControlState](text, strict: true)!
	if data.schema != 'ibex-net-state/v1' || data.values.len == 0 || data.values.len > 4096
		|| data.used.len > 8192 || root['values']! !is []json2.Any || root['used']! !is []json2.Any {
		return error('Invalid control state schema or size')
	}
	rows := root['values']!.as_array()
	mut contracts := map[string]string{}
	mut seen := map[string]bool{}
	for i, row in data.values {
		registry_fields[StateValue](rows[i].as_map(), 'state value')!
		if !registry_id(row.target) || !valid_contract_id(row.contract)
			|| !valid_change_value(row.intent, row.value)
			|| (row.intent == 'system.name' && row.port != '')
			|| (row.intent == 'interface.description' && !wire_segment(row.port))
			|| (row.target in contracts && contracts[row.target] != row.contract) {
			return error('Invalid state value')
		}
		key := row.target + ':' + row.intent + ':' + row.port
		if key in seen { return error('Duplicate state value') }
		contracts[row.target] = row.contract
		seen[key] = true
	}
	if data.used.any(!registry_id(it)) { return error('Invalid change ID in journal') }
	registry_unique(data.used, 'change journal')!
	return data
}

$if unix {
	#include <sys/file.h>
	#include <stdio.h>
	#include <fcntl.h>
	fn C.openat(dir int, name &char, flags int, ...int) int
	fn C.fsync(fd int) int
	fn C.renameat(from_dir int, src &char, to_dir int, dst &char) int
	fn C.unlinkat(dir int, name &char, flags int) int
	fn C.flock(fd int, op int) int

	// Pin the containing directory, rejecting links in every path component.
	// Keep the lock on this stable inode across replacement of the data file.
	fn state_directory(path string) !int {
		flags := C.O_DIRECTORY | C.O_NOFOLLOW | C.O_RDONLY | C.O_CLOEXEC
		mut dir := C.open(c'/', flags)
		if dir < 0 { return error('Cannot open state directory') }
		for part in os.dir(path).split('/') {
			if part == '' || part == '.' { continue }
			next := C.openat(dir, &char(part.str), flags)
			C.close(dir)
			if next < 0 { return error('Expected a local state directory without links') }
			dir = next
		}
		return dir
	}

	fn read_control_state(dir int, name string) !ControlState {
		fd := C.openat(dir, &char(name.str), C.O_NOFOLLOW | C.O_RDONLY | C.O_NONBLOCK | C.O_CLOEXEC)
		if fd < 0 { return error('Cannot open control state') }
		defer { C.close(fd) }
		mut st := C.stat{}
		if C.fstat(fd, &st) != 0 || u32(st.st_mode) & u32(C.S_IFMT) != u32(C.S_IFREG)
			|| st.st_nlink != 1 || st.st_size < 1 || st.st_size > state_limit {
			return error('Expected a single regular control state file of at most 1 MiB')
		}
		mut bytes := []u8{len: int(st.st_size) + 1}
		if C.read(fd, bytes.data, u32(bytes.len)) != bytes.len - 1 {
			return error('Incomplete control state read')
		}
		return decode_control_state(bytes[..bytes.len - 1].bytestr()) or {
			return error('Invalid control state')
		}
	}

	// The change journal and value advance in one atomic operation. A crash
	// before rename leaves the prior snapshot usable, with no partial update.
	fn replace_control_state(dir int, name string, state ControlState) ! {
		text := json2.encode(state, prettify: true, indent_string: '  ') + '\n'
		if text.len > state_limit { return error('Control state capacity exceeded') }
		temp := '.ibex-change-' + rand.uuid_v4()
		fd := C.openat(dir, &char(temp.str), C.O_EXCL | C.O_CREAT | C.O_WRONLY | C.O_CLOEXEC, 0o600)
		if fd < 0 { return error('Cannot create pending control state') }
		mut committed := false
		defer {
			C.close(fd)
			if !committed { C.unlinkat(dir, &char(temp.str), 0) }
		}
		if C.write(fd, text.str, u32(text.len)) != text.len || C.fsync(fd) != 0
			|| C.renameat(dir, &char(temp.str), dir, &char(name.str)) != 0 {
			return error('Cannot commit control state')
		}
		committed = true
		if C.fsync(dir) != 0 { return error('Unconfirmed state commit. Check before retrying.') }
	}
}

// change_state supports disposable, operator-owned local fixtures. Supply an
// existing copy so a typo cannot silently initialize a new replay journal.
pub fn change_state(path string) !StateTransport {
	$if unix {
		if path == '' || path.ends_with('/') || path.bytes().any(it < 32 || it == 127)
			|| '..' in path.split('/') {
			return error('Invalid control state path')
		}
		absolute := if path.starts_with('/') { path } else { os.getwd() + '/' + path }
		dir := state_directory(absolute)!
		defer { C.close(dir) }
		read_control_state(dir, os.file_name(absolute))!
		return StateTransport{ path: absolute }
	} $else {
		return error('Local control state requires Unix')
	}
}

pub fn (mut t StateTransport) compare_and_set(plan ChangePlan) !ChangeReceipt {
	$if unix {
		if t.path == '' || !valid_change_plan(plan) { return error('Invalid change plan') }
		dir := state_directory(t.path)!
		defer { C.close(dir) }
		if C.flock(dir, C.LOCK_EX | C.LOCK_NB) != 0 { return error('Control state busy') }
		name := os.file_name(t.path)
		state := read_control_state(dir, name)!
		if plan.change_id in state.used || state.used.len >= 8192 {
			return error('Change ID already used or journal full')
		}
		for i, item in state.values {
			if item.target != plan.target || item.intent != plan.intent || item.port != plan.port {
				continue
			}
			if item.contract != plan.contract || item.value != plan.expected {
				return error('Control state version or current value changed')
			}
			mut values := state.values.clone()
			values[i] = StateValue{ ...item, value: plan.value }
			mut used := state.used.clone()
			used << plan.change_id
			next := ControlState{ ...state, values: values, used: used }
			replace_control_state(dir, name, next)!
			observed := read_control_state(dir, name)!
			if observed != next { return error('Control state readback failed') }
			return ChangeReceipt{
				target:    item.target
				contract:  item.contract
				change_id: plan.change_id
				approval:  plan.approval
				before:    item.value
				after:     observed.values[i].value
			}
		}
		return error('Target field missing from control state')
	} $else {
		return error('Local control state requires Unix')
	}
}

// A dedicated write connector must independently verify contract, permissions
// and change ID, compare the observed value, apply once and read back. Never
// retry after a timeout or invalid reply, as the change may have taken effect.
pub fn change_socket(path string) !ChangeSocketTransport {
	socket_transport(path)!
	return ChangeSocketTransport{ path: path }
}

fn decode_change_receipt(frame string, plan ChangePlan) !ChangeReceipt {
	if !frame.ends_with('\n') || frame.count('\n') != 1 { return error('Invalid receipt frame') }
	fields := parse_object(frame)!
	registry_fields[ChangeReceipt](fields, 'receipt')!
	receipt := json2.decode[ChangeReceipt](frame, strict: true)!
	if !change_receipt_matches(receipt, plan) {
		return error('Change receipt mismatch')
	}
	return receipt
}

pub fn (mut t ChangeSocketTransport) compare_and_set(plan ChangePlan) !ChangeReceipt {
	$if unix {
		if t.path == '' || !valid_change_plan(plan) { return error('Invalid change plan') }
		line := json2.encode(ChangeFrame{ op: 'compare_and_set', plan: plan }) + '\n'
		if line.len > bridge_limit { return error('Control request too large') }
		frame := bridge_exchange(t.path, line, time.now().add(2 * time.second)) or {
			return error('Control connector outcome unknown')
		}
		return decode_change_receipt(frame, plan) or { return error('Unconfirmed connector reply') }
	} $else {
		return error('Unix socket connectors are unavailable on this platform')
	}
}

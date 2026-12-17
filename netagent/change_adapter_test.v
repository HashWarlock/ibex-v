module netagent

import io
import json2
import net.unix
import os
import rand
import time

fn adapter_fixture() string {
	return $embed_file('@VMODROOT/examples/network/vendors/control-state.json').to_string()
}

// Exercise the transport boundary independently of the grant and approval tests.
fn adapter_plan(change_id string, expected string, value string) !ChangePlan {
	hash := 'sha256:' + 'a'.repeat(64)
	draft := ChangePlan{
		target:        'cat12'
		contract:      'c9300@17.12.1'
		protocol:      'snmp'
		intent:        'system.name'
		change_id:     change_id
		expected:      expected
		value:         value
		registry_hash: hash
		memory_hash:   hash
		policy_hash:   hash
	}
	plan := ChangePlan{ ...draft, outbound: change_wire(draft, '')! }
	return ChangePlan{ ...plan, approval: change_digest(plan) }
}

fn test_change_state_schema_is_strict() ! {
	text := adapter_fixture()
	original := decode_control_state(text)!
	assert original.values.len == 3
	assert original.used.len == 0
	for bad in [
		text.replace('ibex-net-state/v1', 'ibex-net-state/v2'),
		text.replace('"used": []', '"used": null'),
		text.replace('"used": []', '"used": ["A", "A"]'),
		text.replace('"used": []', '"used": ["bad ID"]'),
		text.replace('"used": []', '"used": [null]'),
		text.replace('"used": []', '"used": [], "new":true'),
		text.replace('"used": []', '"used": [], "used":[]'),
		text.replace('"value": "dublin-lab"', '"value": null'),
		text.replace('"value": "dublin-lab"', '"value": "invalid;host"'),
		text.replace('"value": "dublin-lab"', '"value": "dublin-lab", "extra": true'),
		text.replace('"port": "uplink"', '"port": ""'),
		text.replace('"port": ""', '"port": "uplink"'),
		text.replace('"interface.description"', '"undocumented.op"'),
		text.replace_once('c9300@17.12.1', 'c9300@17.9.1'),
		text.replace('"interface.description"', '"system.name"').replace('"uplink"', '""').replace('old uplink', 'duplicate'),
	] {
		if _ := decode_control_state(bad) {
			assert false, 'Expected control state rejection: ${bad}'
		}
	}
}

fn test_change_state_atomic_updates_and_durable_replay_guard() ! {
	$if unix {
		dir := os.join_path(os.real_path(os.temp_dir()), 'ibex-change-' + rand.uuid_v4())
		os.mkdir(dir, mode: 0o700)!
		defer { os.rmdir_all(dir) or {} }
		path := os.join_path(dir, 'state.json')
		os.write_file(path, adapter_fixture())!
		mut state := change_state(path)!
		plan := adapter_plan('CHG-1', 'dublin-lab', 'west-lab')!
		for reject in [ChangePlan{ ...plan, value: 'east-lab' },
			adapter_plan('CHG-2', 'stale', 'east-lab')!] {
			if _ := state.compare_and_set(reject) {
				assert false
			}
			assert os.read_file(path)! == adapter_fixture()
		}
		receipt := state.compare_and_set(plan)!
		assert receipt.before == 'dublin-lab' && receipt.after == 'west-lab'
		assert receipt.change_id == plan.change_id && receipt.approval == plan.approval
		written := decode_control_state(os.read_file(path)!)!
		assert written.used == ['CHG-1'] && written.values[0].value == 'west-lab'
		assert written.values[1..] == decode_control_state(adapter_fixture())!.values[1..]
		// Restore the old value via a new change. The original ID must remain spent.
		mut reopened := change_state(path)!
		reopened.compare_and_set(adapter_plan('CHG-2', 'west-lab', 'dublin-lab')!)!
		mut restarted := change_state(path)!
		if _ := restarted.compare_and_set(plan) {
			assert false
		}
		assert decode_control_state(os.read_file(path)!)!.used == ['CHG-1', 'CHG-2']
		assert os.ls(dir)! == ['state.json']
	}
}

$if unix {
	fn contend_for_state(path string, id int) bool {
		mut state := change_state(path) or { return false }
		plan := adapter_plan('CHG-' + id.str(), 'dublin-lab', 'lab-' + id.str()) or { return false }
		state.compare_and_set(plan) or { return false }
		return true
	}
}

fn test_only_one_concurrent_writer_can_change_a_value() ! {
	$if unix {
		dir := os.join_path(os.real_path(os.temp_dir()), 'ibex-change-' + rand.uuid_v4())
		os.mkdir(dir, mode: 0o700)!
		defer { os.rmdir_all(dir) or {} }
		path := os.join_path(dir, 'state.json')
		os.write_file(path, adapter_fixture())!
		mut attempts := []thread bool{}
		for i in 0 .. 8 {
			attempts << spawn contend_for_state(path, i)
		}
		results := attempts.wait()
		assert results.filter(it).len == 1
		state := decode_control_state(os.read_file(path)!)!
		winner := results.index(true).str()
		assert state.used == ['CHG-' + winner]
		assert state.values[0].value == 'lab-' + winner
	}
}

fn test_change_state_rechecks_contract_lock_and_links_at_commit() ! {
	$if unix {
		dir := os.join_path(os.real_path(os.temp_dir()), 'ibex-change-' + rand.uuid_v4())
		os.mkdir(dir, mode: 0o700)!
		defer { os.rmdir_all(dir) or {} }
		path := os.join_path(dir, 'state.json')
		os.write_file(path, adapter_fixture())!
		mut state := change_state(path)!
		plan := adapter_plan('CHG-1', 'dublin-lab', 'west-lab')!
		while_locked := state_directory(path)!
		assert C.flock(while_locked, C.LOCK_EX | C.LOCK_NB) == 0
		if _ := state.compare_and_set(plan) {
			assert false
		}
		C.close(while_locked)
		assert os.read_file(path)! == adapter_fixture()
		drift := adapter_fixture().replace('c9300@17.12.1', 'c9300@17.9.1')
		os.write_file(path, drift)!
		if _ := state.compare_and_set(plan) {
			assert false
		}
		assert os.read_file(path)! == drift
		backing := os.join_path(dir, 'real.json')
		os.write_file(backing, adapter_fixture())!
		os.rm(path)!
		os.symlink(backing, path)!
		if _ := state.compare_and_set(plan) {
			assert false
		}
		if _ := change_state(path) {
			assert false
		}
		parent := os.join_path(dir, 'alias')
		os.symlink(dir, parent)!
		if _ := change_state(os.join_path(parent, 'real.json')) {
			assert false
		}
		assert os.read_file(backing)! == adapter_fixture()
		os.rm(parent)!
	}
}

$if unix {
	fn capture_change(mut server unix.StreamListener, reply string) !string {
		mut conn := server.accept()!
		defer { conn.close() or {} }
		input := io.read_all(reader: conn)!.bytestr()
		conn.write_string(reply)!
		return input
	}
}

fn test_change_connector_exact_receipt() ! {
	plan := adapter_plan('CHG-1', 'dublin-lab', 'west-lab')!
	receipt := ChangeReceipt{
		target:    plan.target
		contract:  plan.contract
		change_id: plan.change_id
		approval:  plan.approval
		before:    plan.expected
		after:     plan.value
	}
	frame := json2.encode(receipt) + '\n'
	assert decode_change_receipt(frame, plan)! == receipt
	for bad in [frame.trim_space(), frame + frame, frame.replace('CHG-1', 'CHG-2'),
		frame.replace('cat12', 'other'), frame.replace(plan.contract, 'c9300@17.9.1'),
		frame.replace('west-lab', 'other'), frame.replace('dublin-lab', 'other'),
		frame.replace(plan.approval, 'junk'), frame.replace('}', ',"debug":true}'),
		frame.replace('}', ',"after":"west-lab"}')] {
		if _ := decode_change_receipt(bad, plan) {
			assert false
		}
	}
	$if unix {
		dir := os.join_path(os.real_path(os.temp_dir()), 'ibex-change-' + rand.uuid_v4())
		os.mkdir(dir, mode: 0o700)!
		defer { os.rmdir_all(dir) or {} }
		path := os.join_path(dir, 'change.sock')
		if _ := change_socket('relative') {
			assert false
		}
		mut adapter := change_socket(path)!
		mut server := unix.listen_stream(path)!
		defer { server.close() or {} }
		server.set_accept_timeout(2 * time.second)
		if _ := adapter.compare_and_set(ChangePlan{ ...plan, protocol: 'api' }) {
			assert false
		}
		expected_frame := '{"op":"compare_and_set","plan":' + json2.encode(plan) + '}\n'
		task := spawn capture_change(mut server, frame)
		assert adapter.compare_and_set(plan)! == receipt
		assert task.wait()! == expected_frame
		invalid := spawn capture_change(mut server, frame.replace('west-lab', 'private'))
		if _ := adapter.compare_and_set(plan) {
			assert false
		} else {
			assert !err.msg().contains('private')
		}
		assert invalid.wait()! == expected_frame
	}
}

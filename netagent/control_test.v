module netagent

import json2
import os

const change_name = '{"target":"cat12","contract":"c9300@17.12.1","intent":"system.name","protocol":"snmp","expected":"dublin-lab","value":"campus-a","change_id":"CHG-007"}'
const change_alias = '{"target":"cat12","contract":"c9300@17.12.1","intent":"interface.description","port":"uplink","protocol":"snmp","expected":"","value":"Building 3 uplink","change_id":"CHG-008"}'
const change_router = '{"target":"ros26","contract":"hap-ax2@7.26","intent":"system.name","protocol":"api","expected":"Riga-Office-GW","value":"branch-1","change_id":"CHG-009"}'

fn control_test_agent() !Agent {
	dir := os.join_path(@VMODROOT, 'examples', 'network', 'vendors')
	return new_agent_with_memory(os.read_file(os.join_path(dir, 'registry.json'))!,
		os.read_file(os.join_path(dir, 'memory.json'))!)!
}

fn test_registered_change_wires() ! {
	a := control_test_agent()!
	plan := a.plan_change(change_name)!
	assert valid_change_plan(plan)
	assert plan.approval.starts_with('sha256:') && plan.approval.len == 71
	assert plan.outbound == ChangeWire{
		protocol:  'snmp'
		operation: 'SET'
		oid:       '1.3.6.1.2.1.1.5.0'
		syntax:    'OCTET STRING'
		value:     'campus-a'
	}
	assert a.plan_change(change_name.replace(',', ', '))! == plan
	as_cli := a.plan_change(change_name.replace('snmp', 'cli'))!
	assert as_cli.approval != plan.approval
	assert as_cli.outbound == ChangeWire{
		protocol: 'cli'
		command:  'hostname campus-a'
		value:    'campus-a'
	}
	assert a.plan_change(change_router)!.outbound == ChangeWire{
		protocol: 'api'
		method:   'POST'
		path:     '/rest/system/identity/set'
		field:    'name'
		value:    'branch-1'
	}
	alias := a.plan_change(change_alias)!
	assert alias.outbound == ChangeWire{
		protocol:  'snmp'
		operation: 'SET'
		oid:       '1.3.6.1.2.1.31.1.1.1.18.302'
		syntax:    'OCTET STRING'
		value:     'Building 3 uplink'
	}
	// A valid digest cannot make an arbitrary outbound wire a writable operation.
	forged := ChangePlan{ ...alias, outbound: ChangeWire{ ...alias.outbound, oid: '1.3.6.1.2.1.2.2.1.7.302' } }
	assert !valid_change_plan(ChangePlan{ ...forged, approval: change_digest(forged) })
	assert !valid_change_plan(ChangePlan{ ...plan, value: 'other' })
	assert !valid_change_plan(ChangePlan{ ...plan, memory_hash: 'sha256:' + '0'.repeat(64) })
	assert !valid_change_plan(ChangePlan{ ...plan, registry_hash: 'sha256:' + '0'.repeat(64) })
	assert !valid_change_plan(ChangePlan{ ...plan, policy_hash: 'sha256:' + '0'.repeat(64) })
}

fn test_change_request_is_narrower_than_operator_input() ! {
	a := control_test_agent()!
	without_graph := new_agent($embed_file('@VMODROOT/examples/network/vendors/registry.json').to_string())!
	if _ := without_graph.plan_change(change_name) {
		assert false, 'Writes require graph grants'
	}
	for bad in [
		change_name.replace('"expected":"dublin-lab",', ''),
		change_name.replace('"target":"cat12"', '"targets":["cat12"]'),
		change_name.replace('"protocol"', '"oid":"1.3.6.1","protocol"'),
		change_name.replace('"target"', r'"\u0074arget":"ros26","target"'),
		change_name.replace('"target"', '"port":"","target"'),
		change_name.replace('"target"', '"approval":"wrong","target"'),
		change_name.replace('"campus-a"', 'null'),
		change_name.replace('"campus-a"', '27'),
		change_name.replace('campus-a', 'dublin-lab'),
		change_name.replace('campus-a', ''),
		change_name.replace('campus-a', 'bad-name-'),
		change_name.replace('campus-a', 'A'.repeat(64)),
		change_name.replace('campus-a', 'old; other'),
		change_name.replace('campus-a', r'x\ny'),
		change_name.replace('dublin-lab', 'bad name'),
		change_name.replace('CHG-007', '../id'),
		change_name.replace('cat12', 'missing'),
		change_name.replace('17.12.1', '17.12.2'),
		change_name.replace('system.name', 'system.contact'),
		change_name.replace('snmp', 'auto'),
		change_name.replace('snmp', 'api'),
		change_router.replace('ros26', 'ros25').replace('7.26', '7.25'),
		change_alias.replace('uplink', 'access'),
		change_alias.replace('uplink', 'absent'),
		change_alias.replace('"port":"uplink",', ''),
		change_alias.replace('Building 3 uplink', 'Z'.repeat(65)),
		change_alias.replace('snmp', 'cli'),
		change_name.repeat(40),
	] {
		if _ := a.plan_change(bad) {
			assert false, bad
		}
	}
	assert valid_change_value('system.name', 'a'.repeat(63))
	assert valid_change_value('interface.description', 'A'.repeat(64))
	assert !valid_change_value('interface.description', 'uplink\n')
	assert !valid_change_value('system.name', '-site')
	assert !valid_change_value('system.name', 'site.example')
	assert !valid_change_value('system.name', '1.2.3.4')
	// A control request cannot enter a proxy pipeline as a read.
	if _ := parse_request(change_name) {
		assert false
	}
	if _ := a.plan_change(json2.encode(a.plan_change(change_name)!)) {
		assert false
	}
}

struct TestChangeAdapter {
	mode string
mut:
	calls int
}

fn (mut t TestChangeAdapter) compare_and_set(p ChangePlan) !ChangeReceipt {
	t.calls++
	assert valid_change_plan(p)
	r := ChangeReceipt{
		target:    p.target
		contract:  p.contract
		change_id: p.change_id
		approval:  p.approval
		before:    p.expected
		after:     p.value
	}
	return match t.mode {
		'target' { ChangeReceipt{ ...r, target: 'ros26' } }
		'firmware' { ChangeReceipt{ ...r, contract: 'c9300@17.9.1' } }
		'id' { ChangeReceipt{ ...r, change_id: 'other' } }
		'digest' { ChangeReceipt{ ...r, approval: '' } }
		'stale' { ChangeReceipt{ ...r, before: 'other' } }
		'readback' { ChangeReceipt{ ...r, after: 'other' } }
		'private' { error('private adapter error') }
		else { r }
	}
}

fn test_change_approval_binds_all_inputs_and_verifies_receipt() ! {
	a := control_test_agent()!
	plan := a.plan_change(change_name)!
	mut recorder := TestChangeAdapter{}
	for changed in [
		change_name.replace('dublin-lab', 'other-site'),
		change_name.replace('campus-a', 'campus-b'),
		change_name.replace('CHG-007', 'CHG-010'),
		change_name.replace('snmp', 'cli'),
		change_alias,
		change_router,
	] {
		assert a.plan_change(changed)!.approval != plan.approval
		if _ := a.apply_change(changed, plan.approval, mut recorder) {
			assert false
		}
	}
	for bad in ['', 'approved', plan.approval + '0'] {
		if _ := a.apply_change(change_name, bad, mut recorder) {
			assert false
		}
	}
	assert recorder.calls == 0
	receipt := a.apply_change(change_name, plan.approval, mut recorder)!
	assert receipt.before == 'dublin-lab' && receipt.after == 'campus-a'
	assert recorder.calls == 1
	for mode in ['target', 'firmware', 'id', 'digest', 'stale', 'readback', 'private'] {
		mut adapter := TestChangeAdapter{ mode: mode }
		if _ := a.apply_change(change_name, plan.approval, mut adapter) {
			assert false, 'Accepted mismatched receipt or failure'
		} else {
			assert !err.msg().contains('private')
		}
		assert adapter.calls == 1
	}
}

fn test_change_approval_expires_after_snapshot_changes() ! {
	dir := os.join_path(@VMODROOT, 'examples', 'network', 'vendors')
	registry := os.read_file(os.join_path(dir, 'registry.json'))!
	memory := os.read_file(os.join_path(dir, 'memory.json'))!
	original := new_agent_with_memory(registry, memory)!
	plan := original.plan_change(change_name)!
	mut recorder := TestChangeAdapter{}
	for replacement in [
		new_agent_with_memory(registry.replace('0.78', '0.80'), memory)!,
		new_agent_with_memory(registry, memory + '\n')!,
	] {
		assert replacement.plan_change(change_name)!.approval != plan.approval
		if _ := replacement.apply_change(change_name, plan.approval, mut recorder) {
			assert false, 'Accepted stale approval after a snapshot change'
		}
	}
	disabled := new_agent_with_memory(registry.replace('"enabled": true', '"enabled": false'), memory)!
	if _ := disabled.apply_change(change_name, plan.approval, mut recorder) {
		assert false, 'Accepted a disabled target'
	}
	assert recorder.calls == 0
}

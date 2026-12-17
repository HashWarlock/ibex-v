module netagent

import crypto.sha256
import json2

pub const max_change_bytes = 4096

// Changes have a separate grammar and transport. Read requests cannot express
// these operations and callers cannot supply an outbound command or an OID.
pub struct ChangeWire {
pub:
	protocol  string
	command   string @[omitempty]
	method    string @[omitempty]
	path      string @[omitempty]
	field     string @[omitempty]
	operation string @[omitempty]
	oid       string @[omitempty]
	syntax    string @[omitempty]
	value     string
}

pub struct ChangePlan {
pub:
	target        string
	contract      string
	intent        string
	protocol      string
	port          string
	expected      string
	value         string
	change_id     string
	registry_hash string
	memory_hash   string
	policy_hash   string
	outbound      ChangeWire
	approval      string @[omitempty]
}

pub struct ChangeReceipt {
pub:
	target    string
	contract  string
	change_id string
	approval  string
	before    string
	after     string
}

// The trusted adapter must authorize its caller, verify actual identity and
// firmware, atomically guard the old value, enforce one-use IDs and read back
// the result. A plan digest identifies the reviewed change, not the reviewer.
pub interface ChangeTransport {
mut:
	compare_and_set(plan ChangePlan) !ChangeReceipt
}

fn valid_change_value(intent string, value string) bool {
	return match intent {
		'system.name' {
			value.len in 1 .. 64 && value[0].is_letter() && value[value.len - 1].is_alnum()
				&& value.bytes().all(it.is_alnum() || it == `-`)
		}
		'interface.description' {
			// An initially unassigned IF-MIB ifAlias is the empty string.
			value.len <= 64 && value.trim_space() == value
				&& value.bytes().all(it.is_alnum() || it in [` `, `.`, `,`, `:`, `-`, `_`, `/`])
		}
		else { false }
	}
}

fn valid_change_fields(plan ChangePlan) bool {
	return registry_id(plan.target) && valid_contract_id(plan.contract)
		&& registry_id(plan.change_id) && plan.protocol in ['cli', 'api', 'snmp']
		&& plan.value != plan.expected && valid_change_value(plan.intent, plan.expected)
		&& valid_change_value(plan.intent, plan.value)
		&& ((plan.intent == 'system.name' && plan.port == '')
			|| (plan.intent == 'interface.description' && plan.protocol == 'snmp'
				&& wire_segment(plan.port)))
}

fn change_digest(plan ChangePlan) string {
	canonical := json2.encode(ChangePlan{ ...plan, approval: '' })
	return 'sha256:' + sha256.hexhash('ibex-net/change/v1\n' + canonical)
}

fn alias_oid(index string) string {
	return '1.3.6.1.2.1.31.1.1.1.18.' + index
}

// Rebuild the complete protocol payload from typed fields. A connector may
// need its own session or configuration-mode setup for the selected operation.
fn change_wire(plan ChangePlan, index string) !ChangeWire {
	base := ChangeWire{ protocol: plan.protocol, value: plan.value }
	if plan.intent == 'interface.description' {
		if plan.protocol != 'snmp' || !oid_arc(index) || index == '0' || index.u64() > 2147483647 {
			return error('Expected a registered positive ifIndex')
		}
		return ChangeWire{ ...base, operation: 'SET', oid: alias_oid(index), syntax: 'OCTET STRING' }
	}
	return match plan.protocol {
		'cli' { ChangeWire{ ...base, command: 'hostname ' + plan.value } }
		'snmp' {
			ChangeWire{ ...base, operation: 'SET', oid: '1.3.6.1.2.1.1.5.0', syntax: 'OCTET STRING' }
		}
		'api' {
			// RouterOS singleton menus use a set command. PATCH requires a record ID.
			ChangeWire{ ...base, method: 'POST', path: '/rest/system/identity/set', field: 'name' }
		}
		else { error('Unsupported write protocol') }
	}
}

// Check structural integrity at the adapter boundary. Only plan_change can
// check authority, graph ownership and the mapping to the actual port index.
fn valid_change_plan(plan ChangePlan) bool {
	if !valid_change_fields(plan) || plan.approval != change_digest(plan) { return false }
	for h in [plan.registry_hash, plan.memory_hash, plan.policy_hash] {
		if h.len != 71 || !h.starts_with('sha256:') || !h[7..].bytes().all(it.is_digit() || (it >= `a` && it <= `f`)) {
			return false
		}
	}
	wire := change_wire(plan, plan.outbound.oid.all_after_last('.')) or { return false }
	return plan.outbound == wire
}

// An exact target, firmware and expected current value are mandatory on every
// change. Read-side aliases, guesses and protocol fallback do not apply.
pub fn (a &Agent) plan_change(text string) !ChangePlan {
	if text.len > max_change_bytes { return error('Change request exceeds 4 KiB') }
	obj := parse_object(text)!
	for key in ['target', 'contract', 'change_id', 'intent', 'protocol', 'expected', 'value'] {
		if key !in obj || obj[key]! !is string { return error('Missing or invalid change field') }
	}
	has_port := obj['intent']!.str() == 'interface.description'
	if (has_port && (obj.len != 8 || 'port' !in obj || obj['port']! !is string))
		|| (!has_port && obj.len != 7) {
		return error('Unexpected or missing change field')
	}
	draft := ChangePlan{
		target:        obj['target']!.str()
		contract:      obj['contract']!.str()
		intent:        obj['intent']!.str()
		protocol:      obj['protocol']!.str()
		port:          if has_port { obj['port']!.str() } else { '' }
		expected:      obj['expected']!.str()
		value:         obj['value']!.str()
		change_id:     obj['change_id']!.str()
		registry_hash: a.registry_hash
		memory_hash:   a.memory_hash
		policy_hash:   a.policy_hash
	}
	if !valid_change_fields(draft) { return error('Invalid change intent, value or identifier') }
	target := a.devices[draft.target] or { return error('Unregistered change target') }
	if !target.enabled || target.contract != draft.contract || draft.protocol !in target.protocols
		|| draft.intent in a.registry.policy.denied
		|| (draft.intent == 'system.name' && draft.intent !in target.allow) {
		return error('Target contract does not permit this change')
	}
	profile := a.profile(draft.target) or { return error('Missing write profile') }
	if (draft.protocol == 'cli' && profile.dialect !in ['iosxe', 'aoscx'])
		|| (draft.protocol == 'api' && profile.dialect != 'routeros')
		|| (draft.intent == 'system.name' && profile.dialect == 'aoscx'
			&& (draft.value.len > 32 || draft.expected.len > 32)) {
		return error('Unsupported device write dialect or value')
	}
	if !a.write_permitted(draft.target, draft.intent, draft.protocol, draft.port) {
		return error('Change outside operator grants')
	}
	mut index := ''
	if has_port {
		for port in target.ports {
			if port.logical == draft.port {
				index = port.snmp
				break
			}
		}
	}
	plan := ChangePlan{ ...draft, outbound: change_wire(draft, index)! }
	approved := ChangePlan{ ...plan, approval: change_digest(plan) }
	if !valid_change_plan(approved) { return error('Invalid change binding') }
	return approved
}

fn change_receipt_matches(receipt ChangeReceipt, plan ChangePlan) bool {
	return receipt.target == plan.target && receipt.contract == plan.contract
		&& receipt.change_id == plan.change_id && receipt.approval == plan.approval
		&& receipt.before == plan.expected && receipt.after == plan.value
}

pub fn (a &Agent) apply_change(text string, approval string, mut adapter ChangeTransport) !ChangeReceipt {
	plan := a.plan_change(text)!
	if plan.approval != approval { return error('Approval does not match this change') }
	receipt := adapter.compare_and_set(plan) or {
		// Failure may follow a committed mutation. Never retry or leak connector details.
		return error('Change unconfirmed. Reconcile the target before retrying')
	}
	if !change_receipt_matches(receipt, plan) {
		return error('Change receipt mismatch. Reconcile the target before retrying')
	}
	return receipt
}

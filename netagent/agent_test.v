module netagent

import math
import json2

fn demo_registry() string {
	return $embed_file('@VMODROOT/examples/network/registry.json').to_string()
}

fn read_cli(command string, targets []string) Request {
	return Request{
		source:  'edge-old'
		targets: targets
		request: Wire{ protocol: 'cli', command: command }
	}
}

fn test_decision_distribution_and_protocol_preference() ! {
	mut a := new_agent(demo_registry())!
	exact := read_cli('show interface eth1 status', ['edge-new'])
	d := a.translate(exact)!
	assert d.decision == 'translate'
	assert math.abs(d.probability - 1.0 / 1.05) < 1e-10
	assert math.abs(d.margin - 0.95 / 1.05) < 1e-10
	assert d.candidates[0].protocol == 'api'
	partial := a.translate(read_cli('show interface eth1 statU', ['edge-new']))!
	assert partial.decision == 'translate'
	assert math.abs(partial.probability - 0.9 / 1.05) < 1e-10
	for targets in [['branch', 'edge-new'], ['edge-new', 'branch']] {
		winner := a.translate(read_cli('show interface eth1 status', targets))!
		assert winner.decision == 'clarify' && winner.reason == 'ambiguous_target'
		assert winner.plan == none
		assert math.abs(winner.probability - 0.8) < 1e-10
		assert math.abs(winner.margin - 0.64) < 1e-10
		assert math.abs(winner.unknown_probability - 0.04) < 1e-10
	}
	peer := a.translate(read_cli('show interface eth1 status', ['edge-peer']))!
	assert peer.plan?.outbound.command == 'display port xe2/1 state'
}

fn test_policy_thresholds_and_snapshot_hashes() ! {
	text := demo_registry()
	mut a := new_agent(text)!
	mut strict := new_agent(text.replace('"min_margin": 0.25', '"min_margin": 0.95'))!
	mut weak := new_agent(text.replace('"prior": 0.2', '"prior": 0.01'))!
	assert a.registry_hash != strict.registry_hash
	assert a.policy_hash != strict.policy_hash
	assert a.registry_hash != weak.registry_hash
	assert a.policy_hash == weak.policy_hash
	low := weak.translate(read_cli('show system name', ['branch']))!
	assert low.decision == 'clarify' && low.reason == 'low_probability'
	assert low.plan == none && low.unknown_probability > low.probability
	small := strict.translate(read_cli('show system name', ['edge-new']))!
	assert small.decision == 'clarify' && small.reason == 'low_margin'
	assert small.plan == none
	assert a.translate(read_cli('show system name', ['edge-new']))!.decision == 'translate'
}

fn test_decisions_have_no_cross_request_state_or_unapproved_plan() ! {
	mut a := new_agent(demo_registry())!
	text := $embed_file('@VMODROOT/examples/network/requests.jsonl').to_string()
	requests := text.trim_space().split_into_lines()
	reasons := ['accepted', 'ambiguous_target', 'accepted', 'accepted', 'ambiguous_target',
		'ambiguous_command', 'route_intent_denied', 'intent_denied']
	first := a.handle(requests[0])!
	for _ in 0 .. 10 {
		for i, req in requests {
			d := a.translate(parse_request(req)!)!
			assert d.reason == reasons[i]
			assert d.decision == if i < 4 && i != 1 {
				'translate'
			} else if i < 6 {
				'clarify'
			} else {
				'deny'
			}
			if i == 1 || i >= 4 {
				assert d.plan == none
				assert !json2.encode(d).contains('"outbound"')
			}
		}
		assert a.handle(requests[0])! == first
	}
}

fn expect_rejection(mut a Agent, req Request, reason string) ! {
	d := a.translate(req)!
	assert d.decision == 'deny' && d.reason == reason, '${reason} vs ${d.reason}'
	assert d.plan == none && d.unknown_probability == 1
}

fn test_target_source_protocol_port_and_version_gates() ! {
	mut a := new_agent(demo_registry())!
	base := read_cli('show system name', ['edge-new'])
	expect_rejection(mut a, Request{ ...base, source: 'unknown' }, 'unknown_source')!
	expect_rejection(mut a, Request{ ...base, targets: ['edge-new', 'typo'] }, 'unknown_target')!
	expect_rejection(mut a, Request{ ...base, targets: ['branch'], to: 'snmp' }, 'unsupported_protocol')!
	expect_rejection(mut a, Request{ ...base, source: 'branch', request: Wire{ protocol: 'snmp', operation: 'GET', oid: '1.3.6.1.2.1.1.5.0' } }, 'source_protocol_denied')!
	expect_rejection(mut a, Request{ ...base, source: 'branch', request: Wire{ protocol: 'cli', command: 'show hostname' } }, 'no_contract_route')!
	expect_rejection(mut a, read_cli('show interface eth2 status', ['edge-peer']), 'unmapped_port')!
	expect_rejection(mut a, read_cli('show interface eth3 status', ['edge-new']), 'unrecognized_request')!
	expect_rejection(mut a, read_cli('display hostname', ['edge-new']), 'unrecognized_request')!
	mut disabled := new_agent(demo_registry().replace_once('"enabled": true', '"enabled": false'))!
	expect_rejection(mut disabled, base, 'source_disabled')!
	expect_rejection(mut disabled, Request{ ...base, source: 'edge-new', targets: ['edge-old'], request: Wire{ protocol: 'cli', command: 'display hostname' } }, 'target_disabled')!
}

fn test_ambiguous_command_is_never_resolved_by_filtering_or_rendering() ! {
	mut a := new_agent(demo_registry().replace('"prior": 0.2', '"prior": 1'))!
	// Only interface.status is allowed on this route. An abbreviated statistics
	// request must never be silently reinterpreted as a status request.
	d := a.translate(read_cli('show interface eth1 st', ['branch']))!
	assert d.probability > 0.78 && d.decision == 'clarify' && d.plan == none
	mut b := new_agent(demo_registry().replace('/v2/chassis/hostname', '/v2/interfaces/xe1/oper-state'))!
	expect_rejection(mut b, read_cli('show system name', ['edge-new']), 'ambiguous_target_binding')!
}

fn test_strict_input_boundaries() ! {
	base := '{"source":"edge-old","targets":["edge-new"],"request":{"protocol":"cli","command":"show system name"}}'
	assert parse_request(base)!.to == 'auto'
	for text in [base + ',', base + '{}', base.repeat(200),
		base.replace('"source"', '"source":null,"source"'),
		base.replace('"command"', r'"\u0063ommand":"show system uptime","command"'),
		base.replace('"command"', '"path":"test","command"'),
		base.replace('"targets"', '"password":"x","targets"'),
		base.replace('["edge-new"]', '["edge-new","edge-new"]'),
		base.replace('["edge-new"]', '"edge-new"'), base.replace('edge-new', '../device'),
		base.replace('"request"', '"to":null,"request"'),
		base.replace('show system name', 'show system name; reload'),
		base.replace('show system name', r'show system name\nshow system uptime'),
		base.replace('"protocol":"cli","command":"show system name"', '"protocol":"api","method":"POST","path":"/v1/system/name"')] {
		if _ := parse_request(text) {
			assert false, text
		}
	}
}

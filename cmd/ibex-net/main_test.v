module main

import netagent

fn test_operator_flags() ! {
	for args in [['mcp', '--fixtures', 'responses.json'], ['proxy', '--socket', '/private/read.sock'],
		['validate', '--registry', 'one', '--registry', 'two'],
		['translate', '--device', 'device.json'], ['register', '--registry', 'one'],
		['register', '--device', 'new'],
		['proxy', '--registry', 'one', '--fixtures', 'two', '--socket', '/three'],
		['proxy', '--registry'], ['translate', '--target', 'unregistered']] {
		if _ := options(args) {
			assert false, args.str()
		}
	}
	assert options(['proxy', '--registry', 'custom', '--socket', '/private/read.sock'])!['--registry'] == 'custom'
}

fn test_registration_validates_snapshot_and_device_scope() ! {
	original := $embed_file('@VMODROOT/examples/network/registry.json').to_string()
	device := $embed_file('@VMODROOT/examples/network/device.json').to_string()
	updated := register_device(original, device)!
	mut agent := netagent.new_agent(updated)!
	assert agent.registry.devices.len == 5
	assert !original.contains('edge-lab')
	for bad in [device.replace('edge-lab', 'edge-old'), device.replace('atlas@2.0', 'atlas@9.9'),
		device.replace('"prior": 1', '"prior": 0'),
		device.replace('"enabled"', '"enabled":false,"enabled"')] {
		if _ := register_device(original, bad) {
			assert false, bad
		}
	}
	req := '{"source":"edge-old","targets":["edge-lab"],"request":{"protocol":"cli","command":"show interface eth1 status"}}'
	assert agent.handle(req)!.contains('/v2/interfaces/xe17/oper-state')
	blocked := req.replace('show interface eth1 status', 'show system uptime')
	reverse := '{"source":"edge-lab","targets":["edge-old"],"request":{"protocol":"cli","command":"display uptime"}}'
	assert agent.handle(blocked)!.contains('target_intent_denied')
	assert agent.handle(reverse)!.contains('source_intent_denied')
}

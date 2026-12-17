module main

import netagent
import os
import rand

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

fn test_control_flags_are_isolated() ! {
	digest := 'sha256:' + 'a'.repeat(64)
	for command in ['validate', 'catalog', 'register', 'translate', 'proxy', 'mcp', 'plan'] {
		for flag in ['--approve', '--state', '--write-socket'] {
			mut args := [command, '--registry', 'inventory']
			if command == 'register' {
				args << ['--device', 'new.json']
			} else {
				args << ['--memory', 'graph']
			}
			options(args)!
			args << [flag, digest]
			if _ := options(args) {
				assert false, args.str()
			}
		}
	}
	for args in [
		['translate', '--memory', 'graph'],
		['register', '--registry', 'r', '--memory', 'graph', '--device', 'new'],
		['plan', '--memory', 'graph'],
		['plan', '--registry', 'r'],
		['apply', '--registry', 'r', '--state', 'test', '--approve', digest],
		['apply', '--registry', 'r', '--memory', 'graph', '--approve', digest],
		['apply', '--registry', 'r', '--memory', 'graph', '--state', 'state', '--write-socket',
			'/sock', '--approve', digest],
		['apply', '--registry', 'r', '--memory', 'graph', '--socket', '/read', '--approve', digest],
		['apply', '--registry', 'r', '--memory', 'graph', '--fixtures', 'replies', '--approve',
			digest],
	] {
		if _ := options(args) {
			assert false, args.str()
		}
	}
	for flag in ['--state', '--write-socket'] {
		mut args := ['apply', '--registry', 'r', '--memory', 'graph', flag, '/private/control']
		if _ := options(args) {
			assert false, 'Accepted missing approval'
		}
		args << ['--approve', 'sha256:' + 'z'.repeat(64)]
		if _ := options(args) {
			assert false, 'Accepted malformed approval'
		}
		args[args.len - 1] = digest
		assert options(args)!['--approve'] == digest
	}
}

fn test_control_input_requires_one_bounded_json_object() ! {
	path := os.join_path(os.temp_dir(), 'ibex-control-${rand.uuid_v4()}')
	defer { os.rm(path) or {} }
	request := '{\n  "value": "test"\n}\n'
	boundary := request + ' '.repeat(netagent.max_change_bytes - request.len)
	for text in [request, boundary, boundary + ' ', '', request + request, request + 'x',
		'{"value":"one","value":"two"}'] {
		os.write_file(path, text)!
		mut file := os.open(path)!
		defer { file.close() }
		if text in [request, boundary] {
			assert read_change(file)! == text
		} else if _ := read_change(file) {
			assert false, 'Accepted invalid control input'
		}
	}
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

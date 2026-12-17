module main

import netagent
import os
import rand

fn mcp_test_agent() !netagent.Agent {
	return netagent.new_agent($embed_file('@VMODROOT/examples/network/registry.json').to_string())!
}

fn test_mcp_handshake_and_tools() ! {
	mut agent := mcp_test_agent()!
	for version in ['2025-11-25', '2025-06-18', 'other'] {
		mut session := new_network_mcp()!
		list := '{"jsonrpc":"2.0","id":"list","method":"tools/list"}'
		assert session.respond(mut agent, list)?.contains('-32002')
		init := '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"${version}"}}'
		reply := netagent.parse_object(session.respond(mut agent, init)?)!
		assert reply['id']!.int() == 1
		result := reply['result']!.as_map()
		assert result['protocolVersion']!.str() == if version == 'other' {
			'2025-11-25'
		} else {
			version
		}
		assert result['serverInfo']!.as_map()['name']!.str() == 'ibex-net'
		assert 'tools' in result['capabilities']!.as_map()
		assert session.respond(mut agent, '{"jsonrpc":"2.0","method":"notifications/initialized"}') == none
		listed := netagent.parse_object(session.respond(mut agent, list)?)!
		assert listed['id']!.str() == 'list'
		tools := listed['result']!.as_map()['tools']!.as_array()
		assert tools.len == 2
		for i, name in ['network_catalog', 'network_translate'] {
			tool := tools[i].as_map()
			assert tool['name']!.str() == name
			assert tool['annotations']!.as_map()['readOnlyHint']!.bool()
			assert !tool['inputSchema']!.as_map()['additionalProperties']!.bool()
		}
	}
}

fn test_mcp_exposes_same_results_as_local_agent() ! {
	mut agent := mcp_test_agent()!
	mut session := new_network_mcp()!
	session.initialized = true
	catalog := '{"jsonrpc":"2.0","id":0,"method":"tools/call","params":{"name":"network_catalog"}}'
	listed := netagent.parse_object(session.respond(mut agent, catalog)?)!
	assert listed['result']!.as_map()['structuredContent']!.as_map() == netagent.parse_object(agent.catalog())!
	requests := $embed_file('@VMODROOT/examples/network/requests.jsonl').to_string().split_into_lines()
	for request in requests {
		line := '{"jsonrpc":"2.0","id":0,"method":"tools/call","params":{"name":"network_translate","arguments":${request}}}'
		reply := netagent.parse_object(session.respond(mut agent, line)?)!
		result := reply['result']!.as_map()
		assert !result['isError']!.bool()
		block := result['content']!.as_array()[0].as_map()
		assert block['type']!.str() == 'text'
		expected := netagent.parse_object(agent.handle(request)!)!
		assert netagent.parse_object(block['text']!.str())! == expected
		assert result['structuredContent']!.as_map() == expected
	}
}

fn test_mcp_errors_do_not_reflect_arguments() ! {
	mut agent := mcp_test_agent()!
	mut session := new_network_mcp()!
	session.initialized = true
	for line, code in {
		'{':                                                                            '-32700'
		'[]':                                                                           '-32600'
		'{"jsonrpc":"2.0","id":1.5,"method":"ping"}':                                   '-32600'
		'{"jsonrpc":"2.0","id":true,"method":"ping"}':                                  '-32600'
		'{"jsonrpc":"2.0","id":2,"method":"ping","method":"ping"}':                     '-32700'
		'{"jsonrpc":"2.0","id":3,"method":"other"}':                                    '-32601'
		'{"jsonrpc":"2.0","id":4,"method":"tools/call","params":[]}':                   '-32602'
		'{"jsonrpc":"2.0","id":5,"method":"tools/list","params":{"cursor":"unknown"}}': '-32602'
		'{"jsonrpc":"2.0","id":6,"method":"ping","params":{"_meta":1}}':                '-32602'
	} {
		assert session.respond(mut agent, line)?.contains('"code":${code}')
	}
	for params in [
		'{"name":"network_catalog","arguments":{"registry":"secret"}}',
		'{"name":"network_translate","arguments":{"source":"edge-old","targets":["edge-new"],"request":{"protocol":"api","method":"GET","path":"/v1/system/uptime","token":"secret"}}}',
		'{"name":"network_translate","arguments":[]}',
		'{"name":"network_translate","policy":"secret"}',
		'{"name":"network_execute"}',
	] {
		reply := session.respond(mut agent, '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":${params}}')?
		assert reply.contains('"code":-32602')
		assert !reply.contains('secret')
	}
}

fn test_mcp_exposes_preview_only_with_memory_and_never_offers_apply() ! {
	mut session := new_network_mcp()!
	session.initialized = true
	mut plain := mcp_test_agent()!
	change := '{"target":"cat12","contract":"c9300@17.12.1","intent":"system.name","protocol":"snmp","change_id":"CHG-007","expected":"dublin-lab","value":"campus-a"}'
	call := '{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"network_plan_change","arguments":${change}}}'
	assert session.respond(mut plain, call)?.contains('"code":-32602')
	mut agent := netagent.new_agent_with_memory($embed_file('@VMODROOT/examples/network/vendors/registry.json').to_string(),
		$embed_file('@VMODROOT/examples/network/vendors/memory.json').to_string())!
	list := '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
	listed := netagent.parse_object(session.respond(mut agent, list)?)!
	tools := listed['result']!.as_map()['tools']!.as_array()
	assert tools.len == 3
	preview := tools[2].as_map()
	assert preview['name']!.str() == 'network_plan_change'
	assert preview['annotations']!.as_map()['readOnlyHint']!.bool()
	assert !preview['inputSchema']!.as_map()['additionalProperties']!.bool()
	response := netagent.parse_object(session.respond(mut agent, call)?)!
	plan := response['result']!.as_map()['structuredContent']!.as_map()
	assert plan['approval']!.str() == agent.plan_change(change)!.approval
	assert plan['memory_hash']!.str() == agent.memory_hash
	assert plan['outbound']!.as_map()['operation']!.str() == 'SET'
	for bad in [
		call.replace('network_plan_change', 'network_apply_change'),
		call.replace('"expected":', '"approve":"secret","expected":'),
		call.replace('"arguments":', '"state":"secret","arguments":'),
		call.replace('"arguments":', '"write_socket":"secret","arguments":'),
		call.replace('"cat12"', '"secret"'),
	] {
		reply := session.respond(mut agent, bad)?
		assert reply.contains('"code":-32602')
		assert !reply.contains('secret')
	}
}

fn test_read_frame_drains_oversize_and_preserves_next_line() ! {
	path := os.join_path(os.temp_dir(), 'ibex-net-${rand.uuid_v4()}')
	limit := 'x'.repeat(max_frame_bytes - 1)
	os.write_file(path, '${limit}\n${limit}x\n${limit}${limit}\nOK\nend')!
	defer { os.rm(path) or {} }
	mut file := os.open(path)!
	defer { file.close() }
	mut buf := []u8{len: max_frame_bytes + 1}
	assert read_frame(file, mut buf)! == max_frame_bytes
	assert read_frame(file, mut buf)! == -1
	assert read_frame(file, mut buf)! == -1
	assert read_frame(file, mut buf)! == 3
	assert buf[..3].bytestr() == 'OK\n'
	assert read_frame(file, mut buf)! == 3
	assert buf[..3].bytestr() == 'end'
	assert read_frame(file, mut buf)! == 0
}

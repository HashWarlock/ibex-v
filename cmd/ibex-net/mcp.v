module main

import json2
import netagent
import os

const max_frame_bytes = 16 * 1024
const mcp_protocols = ['2025-11-25', '2025-06-18']

// Callers reuse a buffer with one extra byte. Drain any oversized line so the
// next request cannot be confused with its tail. Return zero at EOF.
fn read_frame(input os.File, mut buf []u8) !int {
	n := input.read_bytes_with_newline(mut buf)!
	if n < buf.len {
		return n
	}
	mut used := n
	for used != 0 && buf[used - 1] != `\n` {
		used = input.read_bytes_with_newline(mut buf)!
	}
	return -1
}

struct NetworkMcp {
	tools      json2.Any
	read_tools json2.Any
mut:
	initialized bool
}

fn new_network_mcp() !NetworkMcp {
	tools := json2.decode[json2.Any]($embed_file('@VMODROOT/docs/network-tools.json').to_string(),
		strict: true
	)!
	mut reads := []json2.Any{}
	for tool in tools.as_map()['tools']!.as_array() {
		name := tool.as_map()['name']!.str()
		if name in ['network_catalog', 'network_translate'] { reads << tool }
	}
	return NetworkMcp{
		tools:      tools
		read_tools: json2.Any({
			'tools': json2.Any(reads)
		})
	}
}

fn mcp_error(id json2.Any, code int, message string) string {
	return json2.encode({
		'jsonrpc': json2.Any('2.0')
		'id':      id
		'error':   json2.Any({
			'code':    json2.Any(code)
			'message': message
		})
	})
}

fn mcp_result(id json2.Any, result json2.Any) string {
	return json2.encode({
		'jsonrpc': json2.Any('2.0')
		'id':      id
		'result':  result
	})
}

// Deny and clarify are valid policy outcomes. Only a malformed request or
// a server failure should surface as a protocol error.
fn mcp_call(mut agent netagent.Agent, id json2.Any, params map[string]json2.Any) string {
	name := params['name'] or { return mcp_error(id, -32602, 'Missing tool name') }
	args := params['arguments'] or { json2.Any(map[string]json2.Any{}) }
	if name !is string || args !is map[string]json2.Any || params.keys().any(it !in [
		'name',
		'arguments',
		'_meta',
	]) {
		return mcp_error(id, -32602, 'Invalid tool parameters')
	}
	text := match name {
		'network_catalog' {
			if args.as_map().len != 0 {
				return mcp_error(id, -32602, 'network_catalog takes no arguments')
			}
			agent.catalog()
		}
		'network_translate' {
			// Only validated request fields enter the policy VM. Never send client
			// values back as part of diagnostics or accept a client-supplied plan.
			request := netagent.parse_request(json2.encode(args)) or {
				return mcp_error(id, -32602, 'Invalid translation request. Check the input schema and network_catalog.')
			}
			decision := agent.translate(request) or {
				return mcp_error(id, -32603, 'Policy evaluation failed')
			}
			json2.encode(decision)
		}
		'network_plan_change' {
			if agent.memory_hash == '' { return mcp_error(id, -32602, 'Unknown tool') }
			// MCP has no control adapter and cannot approve a change. The digest
			// identifies the reviewed plan for a separate operator invocation.
			plan := agent.plan_change(json2.encode(args)) or {
				return mcp_error(id, -32602, 'Invalid or unauthorized change request')
			}
			json2.encode(plan)
		}
		else { return mcp_error(id, -32602, 'Unknown tool') }
	}
	structured := json2.decode[json2.Any](text, strict: true) or {
		return mcp_error(id, -32603, 'Invalid agent response')
	}
	block := json2.Any({
		'type': json2.Any('text')
		'text': text
	})
	return mcp_result(id, {
		'content':           json2.Any([block])
		'structuredContent': structured
		'isError':           false
	})
}

fn (mut session NetworkMcp) respond(mut agent netagent.Agent, line string) ?string {
	if line.len > max_frame_bytes {
		return mcp_error(json2.null, -32600, 'Request exceeds 16 KiB')
	}
	msg := netagent.parse_object(line) or {
		if err.code() == 32600 {
			return mcp_error(json2.null, -32600, 'Invalid request')
		}
		return mcp_error(json2.null, -32700, 'Parse error')
	}
	protocol := msg['jsonrpc'] or { return mcp_error(json2.null, -32600, 'Invalid request') }
	method := msg['method'] or { return mcp_error(json2.null, -32600, 'Invalid request') }
	if protocol != json2.Any('2.0') || method !is string {
		return mcp_error(json2.null, -32600, 'Invalid request')
	}
	raw_id := msg['id'] or { return none }
	// json2.Any decodes all JSON numbers as f64. Echo only safe integer IDs.
	id := if raw_id is f64 {
		if raw_id < -9007199254740991.0 || raw_id > 9007199254740991.0 || f64(i64(raw_id)) != raw_id {
			return mcp_error(json2.null, -32600, 'Invalid request')
		}
		json2.Any(i64(raw_id))
	} else if raw_id is string {
		json2.Any(raw_id)
	} else {
		return mcp_error(json2.null, -32600, 'Invalid request')
	}
	params := msg['params'] or { json2.Any(map[string]json2.Any{}) }
	if params !is map[string]json2.Any {
		return mcp_error(id, -32602, 'Expected an object for params')
	}
	if metadata := params['_meta'] {
		if metadata !is map[string]json2.Any {
			return mcp_error(id, -32602, 'Expected an object for _meta')
		}
	}
	if method in ['ping', 'tools/list'] && params.keys().any(it != '_meta') {
		return mcp_error(id, -32602, 'Unexpected method parameters')
	}
	if method == 'ping' { return mcp_result(id, map[string]json2.Any{}) }
	if method == 'initialize' {
		version := params['protocolVersion'] or { return mcp_error(id, -32602, 'Missing protocolVersion') }
		if version !is string { return mcp_error(id, -32602, 'Expected a protocol version string') }
		selected := if version in mcp_protocols { version } else { mcp_protocols[0] }
		session.initialized = true
		return mcp_result(id, {
			'protocolVersion': json2.Any(selected)
			'capabilities':    json2.Any({
				'tools': json2.Any(map[string]json2.Any{})
			})
			'serverInfo':      json2.Any({
				'name':    json2.Any('ibex-net')
				'version': '0.1.0'
			})
		})
	}
	if !session.initialized { return mcp_error(id, -32002, 'Initialize the server first') }
	return match method {
		'tools/list' {
			mcp_result(id, if agent.memory_hash == '' { session.read_tools } else { session.tools })
		}
		'tools/call' { mcp_call(mut agent, id, params) }
		else { mcp_error(id, -32601, 'Method not found') }
	}
}

fn serve_mcp(mut agent netagent.Agent) ! {
	mut session := new_network_mcp()!
	input := os.stdin()
	mut output := os.stdout()
	mut buf := []u8{len: max_frame_bytes + 1}
	for {
		n := read_frame(input, mut buf)!
		if n == 0 { return }
		if n < 0 {
			output.writeln(mcp_error(json2.null, -32600, 'Request exceeds 16 KiB'))!
		} else if reply := session.respond(mut agent, buf[..n].bytestr()) {
			output.writeln(reply)!
		} else {
			continue
		}
		output.flush()
	}
}

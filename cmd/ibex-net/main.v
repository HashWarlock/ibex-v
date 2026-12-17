module main

import netagent
import os
import json2

const usage = 'Usage: ibex-net COMMAND [--registry FILE] [--memory FILE] [OPTIONS]

  validate                   Check contracts, policy and registered devices
  register --device FILE     Print an updated registry without editing the original
  catalog                    Print the registry and its audit hashes
  translate                  Read one JSON request from stdin
  proxy                      Translate one JSON request per line on stdin
    --fixtures FILE          Simulate replies from exact target/request pairs
    --socket PATH            Forward authorized reads to a local Unix connector
  mcp                        Serve network_catalog and network_translate over stdio
                             With memory, also offer network_plan_change previews
  review --reviewer ID --outcome correct|incorrect
                             Print a proposed reviews document for one read
  plan                       Preview one change from stdin and print its digest
  apply --approve DIGEST     Apply one change using exactly one write adapter
    --state FILE             Compare and set an offline sandbox state
    --write-socket PATH      Use a dedicated operator-owned Unix connector

Reads default to the embedded demo registry. Use --registry with --memory,
register or --socket. Registration requires a fresh memory export afterward.
Plan and apply require an explicit registry and memory snapshot. Supply one
change object of at most 4 KiB on stdin and close it. Only apply can write.'

fn load_file(path string) !string {
	if !os.is_file(path) || os.file_size(path) > 1048576 {
		return error('Expected a regular file of at most 1 MiB')
	}
	return os.read_file(path)!
}

fn options(args []string) !map[string]string {
	if args.len % 2 != 1 { return error(usage) }
	command := args[0]
	allowed := match command {
		'validate', 'catalog', 'translate', 'plan', 'mcp' { ['--registry', '--memory'] }
		'register' { ['--registry', '--device'] }
		'review' { ['--registry', '--memory', '--reviewer', '--outcome'] }
		'proxy' { ['--registry', '--memory', '--fixtures', '--socket'] }
		'apply' { ['--registry', '--memory', '--approve', '--state', '--write-socket'] }
		else { return error(usage) }
	}
	mut opts := map[string]string{}
	for i := 1; i < args.len; i += 2 {
		key := args[i]
		if key !in allowed || key in opts
			|| args[i + 1] == '' || args[i + 1].starts_with('--') {
			return error(usage)
		}
		opts[key] = args[i + 1]
	}
	if (command == 'register' && '--device' !in opts)
		|| ('--socket' in opts && '--fixtures' in opts)
		|| (command in ['plan', 'apply', 'review'] && '--memory' !in opts)
		|| (command == 'review' && ('--reviewer' !in opts || opts['--outcome'] !in [
			'correct',
			'incorrect',
		]))
		|| (('--socket' in opts || '--device' in opts || '--memory' in opts) && '--registry' !in opts) {
		return error(usage)
	}
	if command == 'apply' {
		if ('--state' in opts) == ('--write-socket' in opts) {
			return error('Apply requires exactly one of --state or --write-socket')
		}
		approval := opts['--approve']
		if approval.len != 71 || !approval.starts_with('sha256:')
			|| !approval[7..].bytes().all(it.is_digit() || (it >= `a` && it <= `f`)) {
			return error('Supply the exact plan digest with --approve')
		}
	}
	return opts
}

// A control invocation accepts a single bounded object, including pretty-printed
// JSON. Never apply the first of multiple messages on an open stream.
fn read_change(input os.File) !string {
	mut buf := []u8{len: netagent.max_change_bytes + 1}
	mut used := 0
	for used < buf.len {
		n := input.read(mut buf[used..]) or {
			if err is os.Eof { break }
			return err
		}
		if n <= 0 { return error('Failed to read change') }
		used += n
	}
	if used == 0 || used > netagent.max_change_bytes {
		return error('Expected one change of at most 4 KiB')
	}
	text := buf[..used].bytestr()
	netagent.parse_object(text)!
	return text
}

fn register_device(text string, device string) !string {
	netagent.parse_registry(text)!
	mut root := netagent.parse_object(text)!
	mut devices := root['devices']!.as_array().clone()
	devices << json2.Any(netagent.parse_object(device)!)
	root['devices'] = devices
	updated := json2.encode(root, prettify: true, indent_string: '  ')
	netagent.parse_registry(updated)!
	return updated
}

fn dispatch(mut agent netagent.Agent, mut adapter netagent.Transport, forward bool, line string) !string {
	if !forward { return agent.handle(line)! }
	exchange := agent.forward(netagent.parse_request(line)!, mut adapter)!
	return json2.encode(exchange)
}

fn proxy(mut agent netagent.Agent, mut adapter netagent.Transport, forward bool) ! {
	input := os.stdin()
	mut buf := []u8{len: max_frame_bytes + 1}
	for {
		n := read_frame(input, mut buf)!
		if n == 0 { break }
		if n < 0 {
			println('{"error":"Request exceeds 16 KiB"}')
			continue
		}
		reply := dispatch(mut agent, mut adapter, forward, buf[..n].bytestr()) or {
			println(json2.encode({
				'error': err.msg()
			}))
			continue
		}
		println(reply)
	}
}

fn run(args []string) ! {
	if args == ['--help'] || args == ['-h'] || args.len == 0 {
		println(usage)
		return
	}
	opts := options(args)!
	text := if path := opts['--registry'] {
		load_file(path)!
	} else {
		$embed_file('@VMODROOT/examples/network/registry.json').to_string()
	}
	if args[0] == 'register' {
		println(register_device(text, load_file(opts['--device'])!)!)
		return
	}
	mut agent := if path := opts['--memory'] {
		netagent.new_agent_with_memory(text, load_file(path)!)!
	} else {
		netagent.new_agent(text)!
	}
	match args[0] {
		'validate' {
			println(json2.encode({
				'devices':       json2.Any(agent.registry.devices.len)
				'contracts':     json2.Any(agent.registry.contracts.len)
				'intents':       json2.Any(agent.registry.intents.len)
				'routes':        json2.Any(agent.registry.routes.len)
				'registry_hash': json2.Any(agent.registry_hash)
				'memory_hash':   json2.Any(agent.memory_hash)
				'policy_hash':   json2.Any(agent.policy_hash)
			}))
		}
		'catalog' { println(agent.catalog()) }
		'plan' { println(json2.encode(agent.plan_change(read_change(os.stdin())!)!)) }
		'apply' {
			change := read_change(os.stdin())!
			if path := opts['--state'] {
				mut state := netagent.change_state(path)!
				println(json2.encode(agent.apply_change(change, opts['--approve'], mut state)!))
			} else {
				mut socket := netagent.change_socket(opts['--write-socket'])!
				println(json2.encode(agent.apply_change(change, opts['--approve'], mut socket)!))
			}
		}
		'translate', 'review' {
			mut buf := []u8{len: max_frame_bytes + 1}
			n := read_frame(os.stdin(), mut buf)!
			if n <= 0 { return error('Expected one JSON line of at most 16 KiB') }
			line := buf[..n].bytestr()
			if args[0] == 'review' {
				println(agent.propose_review(netagent.parse_request(line)!, opts['--reviewer'], opts['--outcome'] == 'correct')!)
			} else {
				println(agent.handle(line)!)
			}
		}
		'mcp' { serve_mcp(mut agent)! }
		'proxy' {
			if path := opts['--socket'] {
				mut socket := netagent.socket_transport(path)!
				proxy(mut agent, mut socket, true)!
			} else if path := opts['--fixtures'] {
				mut fixture := netagent.fixtures(load_file(path)!)!
				proxy(mut agent, mut fixture, true)!
			} else {
				mut empty := netagent.FixtureTransport{}
				proxy(mut agent, mut empty, false)!
			}
		}
		else { return error(usage) }
	}
}

fn main() {
	run(os.args[1..]) or {
		eprintln(err.msg())
		exit(1)
	}
}

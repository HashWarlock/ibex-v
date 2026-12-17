module main

import netagent
import os
import json2

const usage = 'Usage: ibex-net COMMAND [--registry FILE] [OPTIONS]

  validate                   Check contracts, policy and registered devices
  register --device FILE     Print an updated registry without editing the original
  catalog                    Print the registry and its audit hashes
  translate                  Read one JSON request from stdin
  proxy                      Translate one JSON request per line on stdin
    --fixtures FILE          Simulate replies from exact target/request pairs
    --socket PATH            Forward authorized reads to a local Unix connector
  mcp                        Serve network_catalog and network_translate over stdio

Defaults to the embedded demo registry. Registration and --socket require
an explicit --registry. Only proxy accepts a single optional reply adapter.'

fn load_file(path string) !string {
	if !os.is_file(path) || os.file_size(path) > 1048576 {
		return error('Expected a regular file of at most 1 MiB')
	}
	return os.read_file(path)!
}

fn options(args []string) !map[string]string {
	if args.len == 0 || args[0] !in ['validate', 'catalog', 'register', 'translate', 'proxy', 'mcp']
		|| args.len % 2 != 1 {
		return error(usage)
	}
	mut opts := map[string]string{}
	for i := 1; i < args.len; i += 2 {
		key := args[i]
		if key !in ['--registry', '--fixtures', '--socket', '--device'] || key in opts
			|| args[i + 1] == '' || args[i + 1].starts_with('--') {
			return error(usage)
		}
		opts[key] = args[i + 1]
	}
	if ('--device' in opts) != (args[0] == 'register')
		|| ('--socket' in opts && '--fixtures' in opts)
		|| (args[0] != 'proxy' && ('--socket' in opts || '--fixtures' in opts))
		|| (('--socket' in opts || '--device' in opts) && '--registry' !in opts) {
		return error(usage)
	}
	return opts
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
	mut agent := netagent.new_agent(text)!
	match args[0] {
		'validate' {
			println(json2.encode({
				'devices':       json2.Any(agent.registry.devices.len)
				'contracts':     json2.Any(agent.registry.contracts.len)
				'intents':       json2.Any(agent.registry.intents.len)
				'routes':        json2.Any(agent.registry.routes.len)
				'registry_hash': json2.Any(agent.registry_hash)
				'policy_hash':   json2.Any(agent.policy_hash)
			}))
		}
		'catalog' { println(agent.catalog()) }
		'translate' {
			mut buf := []u8{len: max_frame_bytes + 1}
			n := read_frame(os.stdin(), mut buf)!
			if n <= 0 { return error('Expected one JSON line of at most 16 KiB') }
			println(agent.handle(buf[..n].bytestr())!)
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

module netagent

import io
import net.unix
import os
import time

fn test_bridge_rejects_malformed_responses() {
	for bad in [
		'',
		'{"value":"UP"}\n',
		'{"contract":"atlas@2.0"}\n',
		'{"contract":"atlas@2.0","value":"UP"}',
		'{"contract":"atlas@2.0","value":"UP"}{}\n',
		'{"contract":"atlas@2.0","value":"UP"}\n{"contract":"atlas@2.0","value":"DOWN"}\n',
		'{"contract":"atlas@2.0","value":"UP","value":"DOWN"}\n',
		'{"contract":"atlas@2.0","value":"UP","v\\u0061lue":"DOWN"}\n',
		'{"contract":"atlas@1.0","contract":"atlas@2.0","value":"UP"}\n',
		'{"contract":"atlas@2.0","value":"UP","debug":"private"}\n',
		'{"contract":"atlas@2.1","value":"UP"}\n',
		'{"contract":"other@2.0","value":"UP"}\n',
		'{"contract":"atlas","value":"UP"}\n',
		'{"contract":null,"value":"UP"}\n',
		'{"contract":"atlas@2.0","value":["UP"]}\n',
		'{"contract":"atlas@2.0","value":1}\n',
		'{"contract":"atlas@2.0","value":null}\n',
		'{"contract":"atlas@2.0","value":"UP\\nDOWN"}\n',
		'{"contract":"atlas@2.0","value":"' + 'X'.repeat(4097) + '"}\n',
	] {
		if _ := bridge_value(bad, 'atlas@2.0') {
			assert false, 'Malformed response accepted'
		}
	}
}

$if unix {
	fn bridge_server(mut listener unix.StreamListener, response string) !string {
		mut conn := listener.accept()!
		defer { conn.close() or {} }
		input := io.read_all(reader: conn)!.bytestr()
		conn.write_string(response)!
		return input
	}
}

fn test_bridge_local_round_trip() ! {
	$if unix {
		for bad in ['', 'relative', '/tmp/../test.sock', '/tmp/\x00name', '/' + 'x'.repeat(103)] {
			if _ := socket_transport(bad) {
				assert false, 'Invalid socket path accepted'
			}
		}
		dir := os.join_path(os.temp_dir(), 'ibex-net-${os.getpid()}')
		os.mkdir(dir, mode: 0o700)!
		defer { os.rmdir(dir) or {} }
		path := os.join_path(dir, 'read.sock')
		mut adapter := socket_transport(path)!
		wire := Wire{ protocol: 'api', method: 'GET', path: '/v2/interfaces/xe1/oper-state' }
		contract := 'atlas@2.0'
		expected := '{"target":"edge-new","contract":"atlas@2.0","request":{"protocol":"api","method":"GET","path":"/v2/interfaces/xe1/oper-state"}}\n'
		if _ := adapter.send('edge-new', contract, wire) {
			assert false, 'Connected to a nonexistent socket'
		} else {
			assert !err.msg().contains(path)
		}
		mut listener := unix.listen_stream(path)!
		defer { listener.close() or {} }
		listener.set_accept_timeout(2 * time.second)

		if _ := adapter.send('edge-new:80', contract, wire) {
			assert false, 'Invalid device ID accepted'
		}
		for invalid in ['', 'atlas', 'atlas@', '@2.0', 'atlas@*', 'atlas@1@2'] {
			if _ := adapter.send('edge-new', invalid, wire) {
				assert false, 'Invalid contract ID accepted'
			}
		}
		if _ := adapter.send('edge-new', contract, Wire{ ...wire, method: 'DELETE' }) {
			assert false, 'Non-read request accepted'
		}
		registry := os.read_file(os.join_path(@VMODROOT, 'examples', 'network', 'registry.json'))!
		mut agent := new_agent(registry)!
		request := Request{
			source:  'edge-old'
			targets: ['edge-new']
			to:      'api'
			request: Wire{ protocol: 'snmp', operation: 'GET', oid: '1.3.6.1.2.1.2.2.1.8.1' }
		}
		for i, value in ['UP', 'DOWN'] {
			server := spawn bridge_server(mut listener, '{"contract":"atlas@2.0","value":"${value}"}\n')
			exchange := agent.forward(request, mut adapter)!
			assert exchange.reply?.value == (i + 1).str()
			assert server.wait()! == expected
		}
		// The line feed counts towards the 16 KiB limit.
		valid := '{"contract":"atlas@2.0","value":"UP"}\n'
		full := ' '.repeat(bridge_limit - valid.len) + valid
		exact := spawn bridge_server(mut listener, full)
		assert adapter.send('edge-new', contract, wire)! == 'UP'
		assert exact.wait()! == expected
		for bad in ['{"contract":"atlas@2.0","value":"UP","debug":"private"}\n',
			'{"contract":"atlas@1.0","value":"UP"}\n', '{"value":"UP"}\n', ' ' + full] {
			server := spawn bridge_server(mut listener, bad)
			if _ := adapter.send('edge-new', contract, wire) {
				assert false, 'Malformed or oversized reply accepted'
			} else {
				assert !err.msg().contains('private')
			}
			assert server.wait()! == expected
		}
		// Nothing reads from the listening socket. The client must time out.
		start := time.now()
		if _ := bridge_exchange(path, expected, start.add(30 * time.millisecond)) {
			assert false, 'Accepted a missing response'
		}
		assert time.now() - start < time.second
	} $else {
		if _ := socket_transport('/tmp/test.sock') {
			assert false, 'Expected an unsupported platform error'
		}
	}
}

module netagent

import json2
import net
import net.unix
import time

const bridge_limit = 16 * 1024

pub struct SocketTransport {
	path string
}

struct BridgeRequest {
	target   string
	contract string
	request  Wire
}

// socket_transport selects an operator-owned Unix stream socket at startup.
// Use a socket in a private directory. Neither the device nor the request can
// override the path. Call Agent.forward to authorize each read before sending.
pub fn socket_transport(path string) !SocketTransport {
	$if unix {
		// Leave room for the NUL terminator on systems with 104-byte sun_path.
		if !path.starts_with('/') || path.ends_with('/') || path.len >= 104
			|| path.bytes().any(it < 32 || it == 127) || '..' in path.split('/') {
			return error('Expected an absolute Unix socket path under 104 bytes')
		}
		return SocketTransport{ path: path }
	} $else {
		return error('Unix socket connectors are unavailable on this platform')
	}
}

pub fn (mut t SocketTransport) send(target string, contract string, wire Wire) !string {
	$if unix {
		if t.path == '' || !registry_id(target) || !valid_contract_id(contract) {
			return error('Invalid connector, target or contract')
		}
		validate_wire(wire)!
		line := json2.encode(BridgeRequest{ target: target, contract: contract, request: wire }) + '\n'
		if line.len > bridge_limit {
			return error('Connector request too large')
		}
		frame := bridge_exchange(t.path, line, time.now().add(2 * time.second)) or {
			return error('Local connector unavailable or timed out')
		}
		return bridge_value(frame, contract) or { return error('Invalid local connector response') }
	} $else {
		return error('Unix socket connectors are unavailable on this platform')
	}
}

fn bridge_value(frame string, expected_contract string) !string {
	if !frame.ends_with('\n') || frame.count('\n') != 1 {
		return error('Expected one newline-terminated response')
	}
	obj := parse_object(frame)!
	contract := obj['contract'] or { return error('Missing connector contract') }
	if contract !is string || contract.str() != expected_contract {
		return error('Unexpected connector contract')
	}
	value := obj['value'] or { return error('Missing connector value') }
	if obj.len != 2 || value !is string {
		return error('Expected exactly a contract and a string value')
	}
	return response_text(value.str())!
}

$if unix {
	// V's default net.unix.connect_stream uses a blocking connect and recv.
	// Set nonblocking mode before connecting so even a full backlog fails
	// promptly. Own the fd here to close it on every path, including dial errors.
	fn bridge_exchange(path string, line string, deadline time.Time) !string {
		// In V's resolve_addrs, .unix ignores the socket type argument.
		addrs := net.resolve_addrs(path, .unix, .tcp)!
		addr := addrs[0]
		fd := net.socket_error(C.socket(C.AF_UNIX, C.SOCK_STREAM, 0))!
		defer { net.close(fd) or {} }
		net.set_blocking(fd, false)!
		net.socket_error(C.connect(fd, voidptr(&addr), addr.len()))!
		mut conn := unix.StreamConn{ sock: unix.StreamSocket{ handle: fd } }
		conn.set_write_deadline(deadline)
		conn.set_read_deadline(deadline)
		conn.write_string(line)!
		net.socket_error(net.shutdown(fd, how: .write))!

		// Require EOF after the line. This also rejects a second response
		// split across multiple reads. One extra byte detects a size violation.
		mut buf := []u8{len: bridge_limit + 1}
		mut used := 0
		for used <= bridge_limit {
			conn.wait_for_read()!
			n := net.socket_error(C.recv(fd, buf[used..].data, buf.len - used, 0))!
			if n == 0 {
				return buf[..used].bytestr()
			}
			used += n
		}
		return error('Connector response too large')
	}
}

module netagent

// A port marker always occupies one complete token. Values are resolved from
// the device inventory in both directions, never copied from caller input.
const port_marker = '{port}'

fn wire_segment(text string) bool {
	return text.len > 0 && text.len <= 128 && text[0].is_alnum() && !text.contains('..')
		&& text.bytes().all(it.is_alnum() || it in [`-`, `_`, `.`])
}

fn cli_token(text string) bool {
	return text.len > 0 && text.len <= 128 && text.split('/').all(wire_segment(it))
}

fn oid_arc(text string) bool {
	return text.len > 0 && text.len <= 10 && (text.len == 1 || text[0] != `0`)
		&& text.bytes().all(it.is_digit()) && text.u64() <= 4294967295
}

fn validate_port(p Port) ! {
	if !wire_segment(p.logical) || !cli_token(p.cli) || !wire_segment(p.api)
		|| !oid_arc(p.snmp) || p.snmp == '0' {
		return error('Invalid logical port or CLI, API or SNMP port mapping')
	}
}

fn (p Port) wire_token(protocol string) string {
	return match protocol {
		'cli' { p.cli }
		'api' { p.api }
		'snmp' { p.snmp }
		else { '' }
	}
}

// Parse the actual protocol grammar rather than accepting free-form text as
// a template. The same rules apply to the registry, input and rendered output.
fn wire_parts(protocol string, text string, pattern bool) ![]string {
	if text.len == 0 || text.len > 512 {
		return error('Expected a nonempty management read of at most 512 bytes')
	}
	if pattern && text.count(port_marker) > 1 {
		return error('Only one port marker is supported')
	}
	match protocol {
		'cli' {
			if text.bytes().any((it < 32 && it != 9) || it > 126) {
				return error('Expected one printable CLI command')
			}
			tokens := text.fields()
			if tokens.len < 2 || tokens.len > 32 || tokens[0].to_lower() !in ['show', 'display',
				'get'] {
				return error('Expected a show, display or get command')
			}
			if pattern && (text != text.to_lower() || tokens.join(' ') != text) {
				return error('CLI templates require lowercase words separated by one space')
			}
			for token in tokens {
				if !(pattern && token == port_marker) && !cli_token(token) {
					return error('Invalid CLI token')
				}
			}
			return tokens
		}
		'api' {
			if text.len < 2 || !text.starts_with('/') {
				return error('Expected an absolute API path without a host')
			}
			segments := text[1..].split('/')
			for segment in segments {
				if !(pattern && segment == port_marker) && !wire_segment(segment) {
					return error('Invalid API path segment')
				}
			}
			return segments
		}
		'snmp' {
			oid := if !pattern && text.starts_with('.') { text[1..] } else { text }
			arcs := oid.split('.')
			if arcs.len < 2 || arcs.len > 128 || arcs[0] !in ['0', '1', '2'] {
				return error('Invalid OID length or root')
			}
			for i, arc in arcs {
				if pattern && arc == port_marker && i >= 2 {
					continue
				}
				if !oid_arc(arc) || (i == 1 && arcs[0] != '2' && arc.u64() > 39) {
					return error('Invalid OID arc')
				}
			}
			return arcs
		}
		else { return error('Unsupported management protocol') }
	}
}

fn validate_binding(b Binding, intent Intent) ! {
	parts := wire_parts(b.protocol, b.pattern, true)!
	if (port_marker in parts) != intent.port {
		return error('Port marker must match the intent scope')
	}
}

fn request_parts(w Wire) ![]string {
	cli := w.command != ''
	api := w.method != '' || w.path != ''
	snmp := w.operation != '' || w.oid != ''
	if w.protocol == 'cli' && !api && !snmp {
		return wire_parts('cli', w.command, false)!
	}
	if w.protocol == 'api' && !cli && !snmp && w.method == 'GET' {
		return wire_parts('api', w.path, false)!
	}
	if w.protocol == 'snmp' && !cli && !api && w.operation == 'GET' {
		return wire_parts('snmp', w.oid, false)!
	}
	return error('Expected a single CLI read, API GET or SNMP GET')
}

fn validate_wire(w Wire) ! {
	request_parts(w)!
}

fn match_parts(input []string, parts []string, b Binding, ports []Port) ?Match {
	if input.len != parts.len {
		return none
	}
	mut logical := ''
	mut quality := 1.0
	for i, part in parts {
		if part == port_marker {
			for port in ports {
				if port.wire_token(b.protocol) == input[i] {
					logical = port.logical
					break
				}
			}
			if logical == '' { return none }
			continue
		}
		word := if b.protocol == 'cli' { input[i].to_lower() } else { input[i] }
		if word == part { continue }
		if b.protocol != 'cli' || i == 0 || word.len < 2 || !part.starts_with(word) {
			return none
		}
		quality *= 0.9
	}
	return Match{ binding: b, port: logical, quality: quality }
}

fn recognize(w Wire, device Device, contract Contract) ![]Match {
	input := request_parts(w)!
	mut exact := []Match{}
	mut partial := []Match{}
	for b in contract.bindings {
		if b.protocol != w.protocol { continue }
		parts := wire_parts(b.protocol, b.pattern, true)!
		if m := match_parts(input, parts, b, device.ports) {
			if m.quality == 1.0 { exact << m } else { partial << m }
		}
	}
	return if exact.len > 0 { exact } else { partial }
}

fn render_wire(b Binding, port Port) !Wire {
	parts := wire_parts(b.protocol, b.pattern, true)!
	if port_marker in parts {
		validate_port(port)!
	}
	text := b.pattern.replace(port_marker, port.wire_token(b.protocol))
	wire := match b.protocol {
		'cli' { Wire{ protocol: 'cli', command: text } }
		'api' { Wire{ protocol: 'api', method: 'GET', path: text } }
		'snmp' { Wire{ protocol: 'snmp', operation: 'GET', oid: text } }
		else { return error('Unsupported management protocol') }
	}
	validate_wire(wire)!
	return wire
}

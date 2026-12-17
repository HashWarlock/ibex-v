module netagent

// A dialect can name a read using a vendor-specific spelling. It still needs
// a matching canonical binding in this exact firmware contract. Its selectors
// are consumed locally and are never passed to an adapter.
struct ReadAlias {
	dialect  string
	protocol string
	intent   string
	pattern  string
	token    string
	base     string
}

// Interface IDs are a single REST resource key. Decode the slash escape
// exactly once in that key only. Do not admit arbitrary URL escapes.
fn interface_key(raw string) ?string {
	if raw.contains('/') { return none }
	token := raw.replace('%2F', '/').replace('%2f', '/')
	if !cli_token(token) { return none }
	return token
}

fn interface_alias(dialect string, intent string, token string) ReadAlias {
	pattern := match dialect {
		'iosxe' {
			if intent == 'interface.status' {
				'show interfaces {port}'
			} else {
				'show interfaces {port} counters'
			}
		}
		'junos' { 'show interfaces {port} detail' }
		else {
			if intent == 'interface.status' {
				'show interface {port}'
			} else {
				'show interface {port} statistics'
			}
		}
	}
	return ReadAlias{ dialect: dialect, protocol: 'cli', pattern: pattern, intent: intent, token: token }
}

fn restconf_read(path string) ?ReadAlias {
	prefix := '/restconf/data/ietf-interfaces:interfaces-state/interface='
	if !path.starts_with(prefix) { return none }
	resource := path[prefix.len..]
	if !resource.contains('/') { return none }
	intent := match resource.all_after('/') {
		'oper-status' { 'interface.status' }
		'statistics/in-octets' { 'interface.in_octets' }
		else { return none }
	}
	token := interface_key(resource.all_before('/'))?
	return interface_alias('iosxe', intent, token)
}

fn aos_read(path string) ?ReadAlias {
	if !path.starts_with('/rest/v') { return none }
	version := path[7..].all_before('/')
	parts := version.split('.')
	if parts.len != 2 || parts.any(it == '' || !it.bytes().all(it.is_digit())) { return none }
	base := '/rest/v' + version + '/system'
	if path == base + '?attributes=hostname' {
		return ReadAlias{ dialect: 'aoscx', protocol: 'api', intent: 'system.name', pattern: base }
	}
	prefix := base + '/interfaces/'
	if !path.starts_with(prefix) { return none }
	resource := path[prefix.len..].split('?')
	if resource.len > 2 { return none }
	token := interface_key(resource[0])?
	selector := if resource.len == 2 { resource[1] } else { 'attributes=link_state' }
	intent := match selector {
		'attributes=link_state' { 'interface.status' }
		'attributes=statistics.rx_bytes' { 'interface.in_octets' }
		else { return none }
	}
	alias := interface_alias('aoscx', intent, token)
	return ReadAlias{ ...alias, base: base }
}

fn routeros_read(path string) ?ReadAlias {
	prefix := '/rest/interface/'
	if !path.starts_with(prefix) { return none }
	resource := path[prefix.len..].split('?.proplist=')
	if resource.len != 2 || !wire_segment(resource[0]) { return none }
	fields := resource[1].split(',')
	if fields.len > 4 || 'running' !in fields { return none }
	for i, field in fields {
		if field !in ['name', 'type', 'running', 'mtu'] || field in fields[..i] { return none }
	}
	return ReadAlias{ dialect: 'routeros', protocol: 'api', intent: 'interface.status', pattern: '/rest/interface/{port}', token: resource[0] }
}

// This is also the inbound grammar gate for shapes outside validate_wire.
// Check native Wire structs as strictly as the JSON representation.
fn vendor_extension(w Wire) ?ReadAlias {
	if w.operation != '' || w.oid != '' { return none }
	if w.protocol == 'cli' && w.path == '' && w.method == '' && w.command in [
		'/system/identity/print',
		'/system identity print',
	] {
		return ReadAlias{ dialect: 'routeros', protocol: 'api', intent: 'system.name', pattern: '/rest/system/identity' }
	}
	if w.protocol != 'api' || w.method != 'GET' || w.command != '' || w.path.len > 512 {
		return none
	}
	if w.path.starts_with('/restconf/') { return restconf_read(w.path) }
	if w.path.starts_with('/rest/v') { return aos_read(w.path) }
	return routeros_read(w.path)
}

fn ios_port(token string) string {
	t := token.to_lower()
	if t.len > 2 && t.starts_with('gi') && t[2].is_digit() { return 'gigabitethernet' + t[2..] }
	return t
}

// A documented IOS keyword can be shortened when the registered command
// set is unambiguous. Shorter prefixes retain the base matcher's uncertainty.
fn ios_keyword(value string, keyword string) bool {
	return value.len >= 3 && keyword.starts_with(value.to_lower())
}

fn cli_alias(w Wire, dialect string) ?ReadAlias {
	if w.protocol != 'cli' { return none }
	parts := w.command.fields()
	if parts.len !in [3, 4] || parts[0].to_lower() != 'show' { return none }
	if dialect == 'iosxe' && ios_keyword(parts[1], 'interfaces') {
		if parts.len == 3 { return interface_alias(dialect, 'interface.status', parts[2]) }
		if ios_keyword(parts[3], 'counters') {
			return interface_alias(dialect, 'interface.in_octets', parts[2])
		}
	}
	if dialect == 'junos' && parts.len == 4 && parts[1].to_lower() == 'interfaces' {
		if parts[2].to_lower() == 'statistics' {
			return interface_alias(dialect, 'interface.in_octets', parts[3])
		}
		if parts[3].to_lower() == 'extensive' {
			return interface_alias(dialect, 'interface.in_octets', parts[2])
		}
	}
	return none
}

fn alias_port(alias ReadAlias, device Device) !Port {
	if alias.token == '' { return Port{} }
	mut selected := Port{}
	for p in device.ports {
		token := p.wire_token(alias.protocol)
		same := if alias.dialect == 'iosxe' {
			ios_port(token) == ios_port(alias.token)
		} else {
			token == alias.token
		}
		if !same { continue }
		if selected.logical != '' { return error('Ambiguous interface alias') }
		selected = p
	}
	if selected.logical == '' { return error('Unknown interface alias') }
	return selected
}

fn normalize_read(req Request, device Device, contract Contract, dialect string) !Request {
	w := req.request
	validate_request(req)!
	alias := vendor_extension(w) or { cli_alias(w, dialect) or { return req } }
	if w.protocol == 'cli' && alias.protocol == 'cli' {
		matches := recognize(w, device, contract)!
		if matches.len > 1 || (matches.len == 1 && matches[0].quality == 1.0) { return req }
	}
	if dialect != alias.dialect || device.contract != contract.id {
		return error('Unregistered vendor dialect')
	}
	if alias.base != '' && !contract.bindings.any(it.protocol == 'api' && it.pattern == alias.base && it.intent == 'system.name') {
		return error('Unregistered API version')
	}
	port := alias_port(alias, device)!
	for b in contract.bindings {
		if b.protocol != alias.protocol || b.intent != alias.intent || b.pattern != alias.pattern {
			continue
		}
		// The dialect cannot collapse a command that already has competing
		// interpretations, even if one is excluded by policy.
		if w.protocol == 'cli' && alias.protocol == 'cli' {
			mut words := w.command.fields()
			if dialect == 'iosxe' { words[2] = port.cli }
			probe := Wire{ protocol: 'cli', command: words.join(' ') }
			candidates := recognize(probe, device, contract)!
			if candidates.len > 1 || (candidates.len == 1 && (candidates[0].binding != b || candidates[0].port != port.logical)) {
				return Request{ ...req, request: probe }
			}
		}
		canonical := render_wire(b, port)!
		check := recognize(canonical, device, contract)!
		if check.len != 1 || check[0].binding != b || check[0].port != port.logical {
			return error('Ambiguous canonical read')
		}
		return Request{ ...req, request: canonical }
	}
	return error('Missing canonical read binding')
}

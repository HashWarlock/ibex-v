module netagent

import encoding.utf8
import json2

// Count object members before and after decoding. The decoder collapses repeated
// keys (including equivalent Unicode escapes). Never accept a second target,
// command or policy field by silently choosing the last value.
fn member_count(value json2.Any) int {
	mut n := 0
	match value {
		map[string]json2.Any {
			for _, child in value.as_map() { n += 1 + member_count(child) }
		}
		[]json2.Any {
			for child in value.as_array() { n += member_count(child) }
		}
		else {}
	}
	return n
}

pub fn parse_object(text string) !map[string]json2.Any {
	if text.len == 0 || text.len > 1048576 || !utf8.validate_str(text) {
		return error('Expected a bounded UTF-8 JSON object')
	}
	body := text.trim(' \t\n\r')
	// json2 accepts trailing separators even in strict mode. A container must
	// consume the entire frame. Scalars still decode to a non-object error.
	container := body.starts_with('{') || body.starts_with('[')
	mut depth := 0
	mut members := 0
	mut quoted := false
	mut escape := false
	for i, c in body {
		if quoted {
			if c < 32 { return error('Invalid control character in JSON') }
			if escape {
				escape = false
			} else if c == `\\` {
				escape = true
			} else if c == `"` {
				quoted = false
			}
			continue
		}
		match c {
			`"` { quoted = true }
			`{`, `[` { depth++ }
			`}`, `]` { depth-- }
			`:` { members++ }
			else {}
		}
		if (container && depth == 0 && i + 1 != body.len) || depth < 0 || depth > 24 {
			return error('Invalid JSON nesting')
		}
	}
	if quoted || depth != 0 { return error('Invalid JSON') }
	raw := json2.decode[json2.Any](text, strict: true) or { return error('Invalid JSON') }
	if raw !is map[string]json2.Any { return error_with_code('Expected a JSON object', 32600) }
	if member_count(raw) != members { return error('Duplicate JSON field') }
	return raw.as_map()
}

fn request_field(obj map[string]json2.Any, key string, size int) !string {
	value := obj[key] or { return error('Missing ${key}') }
	if value !is string || value.str().trim_space() == '' || value.str().len > size {
		return error('Invalid ${key}')
	}
	return value.str()
}

// Preserve strict wire validation for fixtures and outbound requests. Only
// the inbound request parser admits graph-scoped vendor syntax.
pub fn parse_wire(raw json2.Any) !Wire {
	wire := decode_wire(raw)!
	validate_wire(wire)!
	return wire
}

fn decode_wire(raw json2.Any) !Wire {
	if raw !is map[string]json2.Any { return error('Expected a request object') }
	obj := raw.as_map()
	protocol := request_field(obj, 'protocol', 4)!
	fields := match protocol {
		'cli' { ['protocol', 'command'] }
		'api' { ['protocol', 'method', 'path'] }
		'snmp' { ['protocol', 'operation', 'oid'] }
		else { return error('Unsupported protocol') }
	}
	if obj.len != fields.len || obj.keys().any(it !in fields) {
		return error('Unexpected or missing field for ${protocol}')
	}
	for key in fields { request_field(obj, key, 512)! }
	return Wire{
		protocol:  protocol
		command:   (obj['command'] or { json2.Any('') }).str()
		method:    (obj['method'] or { json2.Any('') }).str()
		path:      (obj['path'] or { json2.Any('') }).str()
		operation: (obj['operation'] or { json2.Any('') }).str()
		oid:       (obj['oid'] or { json2.Any('') }).str()
	}
}

fn validate_request(req Request) ! {
	if req.to !in ['auto', 'api', 'cli', 'snmp'] { return error('Invalid output protocol') }
	if !registry_id(req.source) || req.targets.len < 1 || req.targets.len > 16 {
		return error('Expected one source and 1 to 16 target IDs')
	}
	for i, id in req.targets {
		if !registry_id(id) || id in req.targets[..i] {
			return error('Expected unique valid target IDs')
		}
	}
	validate_wire(req.request) or {
		if _ := vendor_extension(req.request) { return }
		return err
	}
}

pub fn parse_request(text string) !Request {
	if text.len > 16384 { return error('Request exceeds 16 KiB') }
	obj := parse_object(text)!
	if obj.keys().any(it !in ['source', 'targets', 'to', 'request']) {
		return error('Unexpected request field')
	}
	items := obj['targets'] or { return error('Missing targets') }
	if items !is []json2.Any || items.as_array().any(it !is string) {
		return error('Expected an array of target IDs')
	}
	req := Request{
		source:  request_field(obj, 'source', 64)!
		targets: items.as_array().map(it.str())
		to:      if 'to' in obj { request_field(obj, 'to', 4)! } else { 'auto' }
		request: decode_wire(obj['request'] or { return error('Missing request') })!
	}
	validate_request(req)!
	return req
}

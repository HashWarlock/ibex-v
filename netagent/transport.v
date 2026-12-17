module netagent

import encoding.utf8
import json2
import strconv

// Transport is supplied by the embedding host. Before dispatching a rendered
// read, it must verify the target's installed model and version match contract.
// Return just the scalar in the target binding's codec.
pub interface Transport {
mut:
	send(target string, contract string, wire Wire) !string
}

// Values are strings throughout, including Counter64 and hundredths of a second.
pub struct Reply {
pub:
	raw        string
	normalized string
	value      string
}

pub struct Exchange {
pub:
	decision Decision
	reply    ?Reply
}

// forward accepts the original request only. Recompute authorization here so
// a supplied or stale plan cannot grant permission to call the adapter.
pub fn (mut a Agent) forward(req Request, mut transport Transport) !Exchange {
	decision := a.translate(req)!
	if decision.decision != 'translate' {
		return Exchange{ decision: decision }
	}
	plan := decision.plan or { return error('Missing authorized translation') }
	raw := transport.send(plan.target, plan.target_contract, plan.outbound) or {
		// Adapter errors may contain private addresses or credentials.
		return error('Target read failed')
	}
	return Exchange{
		decision: decision
		reply:    convert_reply(raw, plan.target_codec, plan.source_codec)!
	}
}

const oper_names = ['up', 'down', 'testing', 'unknown', 'dormant', 'notPresent', 'lowerLayerDown']

fn oper_value(index int, codec string) !string {
	return match codec {
		'oper_code' { (index + 1).str() }
		'oper_lower' { oper_names[index].to_lower() }
		'oper_upper' { oper_names[index].to_upper() }
		else { error('Incompatible operational status codec') }
	}
}

fn unsigned_value(raw string, bits int) !u64 {
	if raw.len == 0 || !raw.bytes().all(it.is_digit()) {
		return error('Expected an unsigned decimal response')
	}
	return strconv.parse_uint(raw, 10, bits) or { return error('Response outside codec range') }
}

// Compose decimal digits before parsing so sub-tick precision and overflow
// cannot be silently lost to floating-point arithmetic.
fn uptime_ticks(raw string, codec string) !u64 {
	if codec == 'ticks' {
		return unsigned_value(raw, 32)!
	}
	parts := raw.split('.')
	if parts.len > 2 || parts[0] == '' || (parts.len == 2 && parts[1].len !in [1, 2]) {
		return error('Expected seconds with at most two decimal places')
	}
	fraction := if parts.len == 2 { parts[1] } else { '' }
	return unsigned_value(parts[0] + fraction + '0'.repeat(2 - fraction.len), 64)!
}

fn response_text(raw string) !string {
	if raw.len > 4096 || !utf8.validate_str(raw) || raw.bytes().any(it < 32 || it == 127) {
		return error('Invalid response text')
	}
	return raw
}

fn convert_reply(raw string, target_codec string, source_codec string) !Reply {
	response_text(raw)!
	if target_codec == 'text' && source_codec == 'text' {
		return Reply{ raw: raw, normalized: raw, value: raw }
	}
	if target_codec == 'uint' && source_codec == 'uint' {
		number := unsigned_value(raw, 64)!.str()
		return Reply{ raw: raw, normalized: number, value: number }
	}
	if target_codec in ['oper_code', 'oper_lower', 'oper_upper'] {
		for index, name in oper_names {
			if raw == oper_value(index, target_codec)! {
				return Reply{ raw: raw, normalized: name, value: oper_value(index, source_codec)! }
			}
		}
		return error('Unknown operational status')
	}
	if target_codec in ['ticks', 'seconds'] && source_codec in ['ticks', 'seconds'] {
		ticks := uptime_ticks(raw, target_codec)!
		if source_codec == 'ticks' && ticks > u64(max_u32) {
			return error('Uptime exceeds the TimeTicks range')
		}
		value := if source_codec == 'seconds' {
			'${ticks / 100}.${ticks % 100:02}'.trim_right('0').trim_right('.')
		} else {
			ticks.str()
		}
		return Reply{ raw: raw, normalized: ticks.str(), value: value }
	}
	return error('Incompatible response codecs')
}

// FixtureTransport emulates the scalar read boundary without a network or shell.
pub struct FixtureTransport {
	responses map[string]string
}

fn fixture_key(target string, contract string, wire Wire) string {
	return target + '\x00' + contract + '\x00' + json2.encode(wire)
}

// fixtures accepts only exact (target, contract, request) matches.
pub fn fixtures(text string) !FixtureTransport {
	root := parse_object(text)!
	entries := root['responses'] or { return error('Missing fixture responses') }
	if root.len != 1 || entries !is []json2.Any {
		return error('Expected an array of fixture responses')
	}
	mut responses := map[string]string{}
	for item in entries.as_array() {
		if item !is map[string]json2.Any || item.as_map().len != 4 {
			return error('Invalid fixture entry')
		}
		fields := item.as_map()
		target := fields['target'] or { return error('Missing fixture target') }
		contract := fields['contract'] or { return error('Missing fixture contract') }
		raw := fields['value'] or { return error('Missing fixture value') }
		if target !is string || !registry_id(target.str()) || raw !is string {
			return error('Expected a target ID and scalar string value')
		}
		if contract !is string || !valid_contract_id(contract.str()) {
			return error('Expected a fixture contract ID of the form model@version')
		}
		wire := parse_wire(fields['request'] or { return error('Missing fixture request') })!
		key := fixture_key(target.str(), contract.str(), wire)
		if key in responses { return error('Duplicate fixture target, contract and request') }
		responses[key] = response_text(raw.str())!
	}
	return FixtureTransport{ responses: responses }
}

pub fn (mut t FixtureTransport) send(target string, contract string, wire Wire) !string {
	return t.responses[fixture_key(target, contract, wire)] or { return error('No matching fixture') }
}

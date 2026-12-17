module netagent

import json2

// Even in strict mode json2 ignores unknown keys and can leave fields at
// their defaults. Require all fields using the same structs as the decoder.
fn registry_fields[T](obj map[string]json2.Any, path string) ! {
	mut count := 0
	$for f in T.fields {
		if f.name !in obj || obj[f.name]! is json2.Null {
			return error('Missing or null field ${path}.${f.name}')
		}
		count++
	}
	if obj.len != count { return error('Unknown field in ${path}') }
}

fn registry_shape(obj map[string]json2.Any) ! {
	registry_fields[Registry](obj, 'registry')!
	registry_fields[Policy](obj['policy']!.as_map(), 'policy')!
	for i, entry in obj['intents']!.as_array() {
		registry_fields[Intent](entry.as_map(), 'intents[${i}]')!
	}
	for i, entry in obj['contracts']!.as_array() {
		contract := entry.as_map()
		registry_fields[Contract](contract, 'contracts[${i}]')!
		for j, binding in contract['bindings']!.as_array() {
			registry_fields[Binding](binding.as_map(), 'contracts[${i}].bindings[${j}]')!
		}
	}
	for i, entry in obj['routes']!.as_array() {
		registry_fields[Route](entry.as_map(), 'routes[${i}]')!
	}
	for i, entry in obj['devices']!.as_array() {
		device := entry.as_map()
		registry_fields[Device](device, 'devices[${i}]')!
		for j, port in device['ports']!.as_array() {
			registry_fields[Port](port.as_map(), 'devices[${i}].ports[${j}]')!
		}
	}
}

fn registry_id(id string) bool {
	return id.len > 0 && id.len <= 64 && id[0].is_alnum() && id[id.len - 1].is_alnum()
		&& id.bytes().all(it.is_alnum() || it in [`.`, `-`, `_`]) && !id.contains('..')
}

fn registry_unique(items []string, label string) ! {
	mut seen := map[string]bool{}
	for item in items {
		if item in seen { return error('Duplicate value in ${label}') }
		seen[item] = true
	}
}

fn registry_codec(kind string, codec string) bool {
	return match kind {
		'text', 'uint' { codec == kind }
		'oper' { codec in ['oper_code', 'oper_lower', 'oper_upper'] }
		'uptime' { codec in ['ticks', 'seconds'] }
		else { false }
	}
}

fn valid_contract_id(id string) bool {
	parts := id.split('@')
	return parts.len == 2 && registry_id(parts[0]) && registry_id(parts[1])
}

fn check_contract(contract Contract, intents map[string]Intent) ! {
	if !valid_contract_id(contract.id) {
		return error('Contract ID must be model@version')
	}
	if contract.bindings.len == 0 || contract.bindings.len > 384 {
		return error('Expected 1 to 384 bindings in ${contract.id}')
	}
	mut commands := map[string]bool{}
	mut bindings := map[string]bool{}
	for b in contract.bindings {
		intent := intents[b.intent] or { return error('Unknown binding intent in ${contract.id}') }
		if b.protocol !in ['cli', 'snmp', 'api'] || !registry_codec(intent.kind, b.codec) {
			return error('Invalid protocol or codec for ${intent.id} in ${contract.id}')
		}
		validate_binding(b, intent)!
		key := '${intent.id}:${b.protocol}'
		// validate_binding requires the canonical spelling of each template.
		command := '${b.protocol}:${b.pattern}'
		if key in bindings || command in commands {
			return error('Duplicate intent binding or command in ${contract.id}')
		}
		bindings[key] = true
		commands[command] = true
	}
}

fn check_device(d Device, contract Contract) ! {
	if !(d.prior > 0 && d.prior <= 1) { return error('Device prior must be in (0, 1]') }
	if d.protocols.len == 0 || d.protocols.len > 3 || d.allow.len == 0 || d.allow.len > 128 || d.ports.len > 4096 {
		return error('Invalid protocols, allow list or port count for ${d.id}')
	}
	registry_unique(d.protocols, 'protocols for ${d.id}')!
	registry_unique(d.allow, 'allow for ${d.id}')!
	for protocol in d.protocols {
		if !contract.bindings.any(it.protocol == protocol) {
			return error('Unsupported protocol for ${d.id}')
		}
	}
	for id in d.allow {
		if !contract.bindings.any(it.intent == id && it.protocol in d.protocols) {
			return error('Unsupported intent for ${d.id}')
		}
	}
	for port in d.ports { validate_port(port)! }
	registry_unique(d.ports.map(it.logical), 'logical ports for ${d.id}')!
	registry_unique(d.ports.map(it.cli), 'CLI ports for ${d.id}')!
	registry_unique(d.ports.map(it.api), 'API ports for ${d.id}')!
	registry_unique(d.ports.map(it.snmp), 'SNMP ports for ${d.id}')!
}

fn check_routes(routes []Route, contracts map[string]Contract) ! {
	mut seen := map[string]bool{}
	for route in routes {
		src := contracts[route.from] or { return error('Unknown source contract in route') }
		dst := contracts[route.to] or { return error('Unknown target contract in route') }
		key := '${src.id}->${dst.id}'
		if key in seen { return error('Duplicate route ${key}') }
		seen[key] = true
		if route.allow.len == 0 || route.allow.len > 128 {
			return error('Invalid route allow list for ${key}')
		}
		registry_unique(route.allow, 'allow for ${key}')!
		for id in route.allow {
			if !src.bindings.any(it.intent == id) || !dst.bindings.any(it.intent == id) {
				return error('Route ${key} allows an intent missing from one of its contracts')
			}
		}
	}
}

// parse_registry validates an entire versioned snapshot before serving requests.
// Routes are directional. Neither reverse nor same-model routes are synthesized.
pub fn parse_registry(text string) !Registry {
	raw := parse_object(text)!
	registry := json2.decode[Registry](text, strict: true) or { return error('Invalid registry field type') }
	if registry.schema != 1 || raw['schema']!.str() != '1' {
		return error('Expected registry schema 1')
	}
	if registry.intents.len !in 1 .. 129 || registry.contracts.len !in 1 .. 129
		|| registry.routes.len > 512 || registry.devices.len !in 1 .. 513 {
		return error('Invalid registry size. Expected 1 to 128 intents and contracts, 1 to 512 devices, and at most 512 routes')
	}
	registry_shape(raw)!
	p := registry.policy
	if !(p.min_probability > 0.5 && p.min_probability <= 1 && p.min_margin > 0
		&& p.min_margin <= 1 && p.unknown_weight > 0 && p.unknown_weight <= 1) {
		return error('Invalid policy thresholds or unknown weight')
	}
	mut intents := map[string]Intent{}
	for intent in registry.intents {
		if !registry_id(intent.id) || intent.id in intents || intent.kind !in ['text', 'uint',
			'oper', 'uptime'] {
			return error('Invalid or duplicate intent')
		}
		intents[intent.id] = intent
	}
	if p.denied.len > intents.len { return error('Too many denied intents') }
	registry_unique(p.denied, 'policy.denied')!
	if p.denied.any(it !in intents) { return error('Unknown denied intent') }
	mut contracts := map[string]Contract{}
	for contract in registry.contracts {
		if contract.id in contracts { return error('Duplicate contract') }
		check_contract(contract, intents)!
		contracts[contract.id] = contract
	}
	check_routes(registry.routes, contracts)!
	registry_unique(registry.devices.map(it.id), 'devices')!
	for d in registry.devices {
		if !registry_id(d.id) { return error('Invalid device ID') }
		contract := contracts[d.contract] or { return error('Unknown contract for ${d.id}') }
		check_device(d, contract)!
	}
	return registry
}

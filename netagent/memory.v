module netagent

import crypto.sha256
import json2

// A reviewed, closed subgraph from Hashstack. Lookups stay local and every
// decision is pinned to the exact snapshot. A hash detects drift, not trust.
struct DeviceProfile {
	device        string
	contract      string
	dialect       string
	domain        string
	managed_ports []string
	grants        []string
}

struct Inventory {
	schema    int
	component string
	profiles  []string
	feedback  string
}

struct GraphDoc {
	id     string
	kind   string
	title  string
	hash   string
	source string
	data   map[string]string
}

struct Review {
	id              string
	origin          string
	reviewer        string
	source_contract string
	target_contract string
	protocol        string
	intent          string
	correct         bool
}

struct History {
	accepted int
	total    int
}

struct ReviewFile {
	reviews []Review
}

struct Memory {
	reviews  []Review
	profiles map[string]DeviceProfile
	history  map[string]History
}

fn checked_document(raw json2.Any) !GraphDoc {
	if raw !is map[string]json2.Any { return error('Expected a Hashstack document') }
	mut fields := raw.as_map().clone()
	registry_fields[GraphDoc](fields, 'Hashstack document')!
	doc := json2.decode[GraphDoc](json2.encode(fields), strict: true)!
	if doc.kind != 'document' || doc.id != 'document:' + doc.source
		|| !doc.source.starts_with('docs/network-memory/') || !doc.source.ends_with('.json')
		|| !registry_id(doc.source.all_after('docs/network-memory/')) || doc.data.len != 1
		|| 'content' !in doc.data {
		return error('Unexpected Hashstack document identity or shape')
	}
	fields.delete('hash')
	// json2 emits sorted map keys, matching the Hashstack canonical hash for
	// these string-only document nodes (including the embedded JSON text).
	if doc.hash != 'sha256:' + sha256.hexhash(json2.encode(fields)) {
		return error('Hashstack document digest mismatch')
	}
	return doc
}

fn review_key(src string, dst string, protocol string, intent string) string {
	return [src, dst, protocol, intent].join('|')
}

fn review_history(text string, registry Registry) !map[string]History {
	raw := parse_object(text)!
	events := raw['reviews'] or { return error('Missing reviews') }
	if raw.len != 1 || events !is []json2.Any || events.as_array().len > 2048 {
		return error('Expected at most 2048 reviewed observations')
	}
	mut seen := map[string]bool{}
	mut result := map[string]History{}
	for item in events.as_array() {
		registry_fields[Review](item.as_map(), 'review')!
		e := json2.decode[Review](json2.encode(item), strict: true)!
		if e.id in seen || e.id.len != 71 || !e.id.starts_with('sha256:')
			|| !e.id[7..].bytes().all(it.is_digit() || it in `a` .. `g`)
			|| e.origin !in ['operator', 'verified'] || !registry_id(e.reviewer)
			|| e.protocol !in ['cli', 'api', 'snmp']
			|| !registry.routes.any(it.from == e.source_contract && it.to == e.target_contract && e.intent in it.allow) {
			return error('Invalid or duplicate calibration review')
		}
		seen[e.id] = true
		key := review_key(e.source_contract, e.target_contract, e.protocol, e.intent)
		before := result[key]
		result[key] = History{ accepted: before.accepted + int(e.correct), total: before.total + 1 }
	}
	return result
}

fn read_memory(text string, registry Registry) !Memory {
	raw := parse_object(text)!
	if raw.len != 3 || raw['schema']! != json2.Any(f64(1)) { return error('Invalid memory schema') }
	anchor := checked_document(raw['inventory']!)!
	if anchor.source != 'docs/network-memory/inventory.json' {
		return error('Unexpected graph root')
	}
	body := anchor.data['content']
	registry_fields[Inventory](parse_object(body)!, 'inventory')!
	inv := json2.decode[Inventory](body, strict: true)!
	children := raw['nodes']!
	if inv.schema != 1 || inv.component != '[[component:Network agent]]' || children !is []json2.Any
		|| inv.profiles.len != registry.devices.len || children.as_array().len != inv.profiles.len + 1 {
		return error('Incomplete or incompatible Hashstack inventory')
	}
	mut nodes := map[string]string{}
	for child in children.as_array() {
		doc := checked_document(child)!
		key := '[[' + doc.id + ']]'
		if key in nodes || doc.id == anchor.id { return error('Duplicate memory document') }
		nodes[key] = doc.data['content']
	}
	registry_unique(inv.profiles, 'profile references')!
	if inv.feedback in inv.profiles { return error('Invalid feedback edge') }
	mut profiles := map[string]DeviceProfile{}
	mut owners := map[string]bool{}
	for ref in inv.profiles {
		content := nodes[ref] or { return error('Unresolved device profile') }
		registry_fields[DeviceProfile](parse_object(content)!, 'device profile')!
		p := json2.decode[DeviceProfile](content, strict: true)!
		device := registry.devices.filter(it.id == p.device && it.contract == p.contract)
		if device.len != 1 || p.device in profiles || p.dialect !in ['iosxe', 'junos', 'aoscx',
			'routeros', 'generic']
			|| (p.domain != '' && !registry_id(p.domain)) || (p.domain == '' && p.managed_ports.len > 0) {
			return error('Unknown, duplicated or stale device profile')
		}
		// Distinct CLI tokens can name the same physical Cisco interface.
		if p.dialect == 'iosxe' {
			registry_unique(device[0].ports.map(ios_port(it.cli)), 'IOS interface aliases')!
		}
		registry_unique(p.grants, 'control grants')!
		for grant in p.grants {
			if grant !in ['system.name:snmp', 'system.name:cli', 'system.name:api',
				'interface.description:snmp']
				|| grant.all_after(':') !in device[0].protocols || (grant == 'system.name:api' && p.dialect != 'routeros')
				|| (grant == 'system.name:cli' && p.dialect !in ['iosxe', 'aoscx'])
				|| (grant == 'interface.description:snmp' && p.managed_ports.len == 0) {
				return error('Invalid or unsupported control grant')
			}
		}
		for port in p.managed_ports {
			key := p.domain + '|' + port
			if key in owners || !device[0].ports.any(it.logical == port) {
				return error('Conflicting or unknown managed port')
			}
			owners[key] = true
		}
		profiles[p.device] = p
	}
	feedback := nodes[inv.feedback] or { return error('Unresolved feedback node') }
	history := review_history(feedback, registry)!
	reviews := json2.decode[ReviewFile](feedback, strict: true)!
	return Memory{ profiles: profiles, history: history, reviews: reviews.reviews }
}

fn (a &Agent) profile(target string) ?DeviceProfile {
	return a.memory.profiles[target] or { return none }
}

fn (a &Agent) write_permitted(target string, intent string, protocol string, port string) bool {
	p := a.profile(target) or { return false }
	return a.memory_hash != '' && intent + ':' + protocol in p.grants
		&& (if intent == 'interface.description' { port in p.managed_ports } else { port == '' })
}

// Ownership resolves alternatives within a single registered domain. A caller
// supplying one target already resolved the choice. Writes never use inference.
fn (a &Agent) owner(targets []string, port string) string {
	if targets.len < 2 || port == '' { return '' }
	mut domain := ''
	mut owner := ''
	for id in targets {
		p := a.profile(id) or { return '' }
		if p.domain == '' || (domain != '' && p.domain != domain) { return '' }
		domain = p.domain
		if port in p.managed_ports { owner = id }
	}
	return owner
}

// An operator can propose one verdict on an already reviewed request.
// Never infer success from a transport reply or update a running graph.
pub fn (mut a Agent) propose_review(req Request, reviewer string, correct bool) !string {
	if a.memory_hash == '' || !registry_id(reviewer) {
		return error('Expected memory and a reviewer ID')
	}
	d := a.translate(req)!
	plan := d.plan or { return error('Only a translated read can be reviewed') }
	id := 'sha256:' + sha256.hexhash(json2.encode(req))
	if a.memory.reviews.any(it.id == id) { return error('Request already reviewed') }
	mut reviews := a.memory.reviews.clone()
	reviews << Review{
		id:              id
		origin:          'operator'
		reviewer:        reviewer
		source_contract: plan.source_contract
		target_contract: plan.target_contract
		protocol:        req.request.protocol
		intent:          plan.intent
		correct:         correct
	}
	proposal := json2.encode(ReviewFile{ reviews: reviews }, prettify: true, indent_string: '  ')
	review_history(proposal, a.registry)!
	return proposal
}

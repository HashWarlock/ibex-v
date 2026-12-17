module netagent

import crypto.sha256
import ibex
import json2

// One immutable operator snapshot and one isolated Ibex session per worker.
pub struct Agent {
	devices    map[string]Device
	contracts  map[string]Contract
	routes     map[string]Route
	checkpoint ibex.Checkpoint
	memory     Memory
pub:
	registry_hash string
	memory_hash   string @[omitempty]
	policy_hash   string
	registry      Registry
mut:
	session ibex.Session
}

struct Catalog {
	profiles      map[string]DeviceProfile @[omitempty]
	registry      Registry
	registry_hash string
	memory_hash   string @[omitempty]
	policy_hash   string
}

pub fn new_agent(text string) !Agent {
	return make_agent(text, parse_registry(text)!, Memory{}, '')!
}

pub fn new_agent_with_memory(text string, snapshot string) !Agent {
	registry := parse_registry(text)!
	memory := read_memory(snapshot, registry)!
	return make_agent(text, registry, memory, 'sha256:' + sha256.hexhash(snapshot))!
}

fn make_agent(text string, registry Registry, memory Memory, memory_hash string) !Agent {
	source := $embed_file('@VMODROOT/netagent/policy.ts').to_string()
	program := ibex.compile(source, 'netagent/policy.ts')!
	session := ibex.open_session(program, ibex.Config{
		allow_console: false
		disable_memo:  true
		fuel:          250000
		timeout_ms:    250
		max_heap_mb:   8
	}, ibex.Host{})!
	mut devices := map[string]Device{}
	mut contracts := map[string]Contract{}
	mut routes := map[string]Route{}
	for d in registry.devices { devices[d.id] = d }
	for c in registry.contracts { contracts[c.id] = c }
	for r in registry.routes { routes[r.from + '>' + r.to] = r }
	return Agent{
		memory:        memory
		memory_hash:   memory_hash
		registry_hash: 'sha256:' + sha256.hexhash(text)
		policy_hash:   'sha256:' + sha256.hexhash(source + '\n' + json2.encode(registry.policy))
		registry:      registry
		devices:       devices
		contracts:     contracts
		routes:        routes
		session:       session
		checkpoint:    session.checkpoint()
	}
}

pub fn (a &Agent) catalog() string {
	return json2.encode(Catalog{ profiles: a.memory.profiles, registry: a.registry, memory_hash: a.memory_hash, registry_hash: a.registry_hash, policy_hash: a.policy_hash })
}

pub fn (mut a Agent) handle(text string) !string {
	return json2.encode(a.translate(parse_request(text)!)!)
}

fn (a &Agent) reject(reason string) Decision {
	return Decision{
		decision:            'deny'
		reason:              reason
		unknown_probability: 1
		memory_hash:         a.memory_hash
		registry_hash:       a.registry_hash
		policy_hash:         a.policy_hash
	}
}

struct Evidence {
	matched Match
	target  Device
	port    Port
	choices []Binding
	blocked string
	history History
}

fn (a &Agent) eligibility(source Device, target Device, intent string) string {
	if !target.enabled { return 'target_disabled' }
	if intent !in source.allow { return 'source_intent_denied' }
	route := a.routes[source.contract + '>' + target.contract] or { return 'no_contract_route' }
	if intent !in route.allow { return 'route_intent_denied' }
	if intent !in target.allow { return 'target_intent_denied' }
	return ''
}

fn (a &Agent) evidence(source Device, target Device, m Match) Evidence {
	intent := m.binding.intent
	row := Evidence{ matched: m, target: target }
	blocked := a.eligibility(source, target, intent)
	if blocked != '' { return Evidence{ ...row, blocked: blocked } }
	mut port := Port{}
	if m.port != '' {
		for p in target.ports {
			if p.logical == m.port {
				port = p
				break
			}
		}
		if port.logical == '' { return Evidence{ ...row, blocked: 'unmapped_port' } }
	}
	mut choices := []Binding{}
	contract := a.contracts[target.contract]
	for protocol in target.protocols {
		for b in contract.bindings {
			if b.intent == intent && b.protocol == protocol {
				choices << b
				break
			}
		}
	}
	if choices.len == 0 { return Evidence{ ...row, blocked: 'no_binding' } }
	return Evidence{ ...row, port: port, choices: choices }
}

fn (row Evidence) as_value() ibex.Value {
	return ibex.object({
		'intent':   ibex.text(row.matched.binding.intent)
		'quality':  ibex.num(row.matched.quality)
		'prior':    ibex.num(row.target.prior)
		'blocked':  ibex.text(row.blocked)
		'accepted': ibex.num(row.history.accepted)
		'reviews':  ibex.num(row.history.total)
		'choices':  ibex.array_value(row.choices.map(ibex.text(it.protocol)))
	})
}

fn (p Policy) as_value() ibex.Value {
	return ibex.object({
		'denied':         ibex.array_value(p.denied.map(ibex.text(it)))
		'minProbability': ibex.num(p.min_probability)
		'minMargin':      ibex.num(p.min_margin)
		'unknownWeight':  ibex.num(p.unknown_weight)
	})
}

fn unit_score(v ibex.Value) !f64 {
	if v.kind != .number || !(v.n >= 0 && v.n <= 1) { return error('Invalid policy score') }
	return v.n
}

pub fn (mut a Agent) translate(req Request) !Decision {
	validate_request(req)!
	source := a.devices[req.source] or { return a.reject('unknown_source') }
	if !source.enabled { return a.reject('source_disabled') }
	profile := a.profile(source.id) or { DeviceProfile{} }
	normalized := normalize_read(req, source, a.contracts[source.contract], profile.dialect) or {
		return a.reject('unrecognized_request')
	}
	if normalized.request.protocol !in source.protocols {
		return a.reject('source_protocol_denied')
	}
	for id in req.targets {
		if id !in a.devices { return a.reject('unknown_target') }
	}
	matches := recognize(normalized.request, source, a.contracts[source.contract])!
	if matches.len == 0 { return a.reject('unrecognized_request') }
	if matches.len * req.targets.len > 128 { return a.reject('too_many_candidates') }
	mut rows := []Evidence{}
	owner := if matches.len == 1 { a.owner(req.targets, matches[0].port) } else { '' }
	for m in matches {
		for id in req.targets {
			row := a.evidence(source, a.devices[id], m)
			key := review_key(source.contract, row.target.contract, req.request.protocol, m.binding.intent)
			rows << Evidence{
				...row
				blocked: if owner != '' && id != owner && row.blocked == '' {
					'not_port_owner'
				} else {
					row.blocked
				}
				history: a.memory.history[key]
			}
		}
	}
	// Restoring also resets the cumulative allocation budget between requests.
	a.session.restore(a.checkpoint)!
	out := a.session.call('decide', [ibex.array_value(rows.map(it.as_value())),
		a.registry.policy.as_value(), ibex.text(req.to), ibex.boolean(matches.len > 1)])
	if !out.report.ok { return error('Ibex policy failed: ' + out.report.error) }
	return a.resolve(out.value, rows, source, req.to, matches.len > 1, owner)!
}

fn (a &Agent) resolve(result ibex.Value, rows []Evidence, source Device, requested string, ambiguous bool, owner string) !Decision {
	verdict := result.field('decision').s
	reason := result.field('reason').s
	probability := unit_score(result.field('probability'))!
	raw_probability := unit_score(result.field('raw_probability'))!
	margin := unit_score(result.field('margin'))!
	unknown := unit_score(result.field('unknown_probability'))!
	scores := result.field('rows')
	if verdict !in ['translate', 'clarify', 'deny'] || reason == '' || scores.kind != .array {
		return error('Invalid policy decision')
	}
	mut candidates := []Candidate{}
	mut mass := unknown
	for i, row in rows {
		score := scores.at(i)
		weight := unit_score(score.field('probability'))!
		mass += weight
		candidates << Candidate{
			target:      row.target.id
			contract:    row.target.contract
			intent:      row.matched.binding.intent
			port:        row.matched.port
			protocol:    score.field('protocol').s
			quality:     row.matched.quality
			prior:       row.target.prior
			probability: weight
			reason:      score.field('reason').s
		}
	}
	if mass < 0.99999999 || mass > 1.00000001 || scores.at(rows.len).kind != .undefined {
		return error('Invalid candidate distribution')
	}
	index := result.field('index')
	winner := int(index.n)
	reviews := if !ambiguous && candidates.filter(it.reason == '').len == 1 && winner >= 0 && winner < rows.len {
		rows[winner].history.total
	} else {
		0
	}
	decision := Decision{
		resolution:          if owner != '' {
			'port_owner'
		} else if rows.len == 1 {
			'explicit'
		} else {
			'candidates'
		}
		raw_probability:     raw_probability
		review_count:        reviews
		decision:            verdict
		reason:              reason
		probability:         probability
		margin:              margin
		unknown_probability: unknown
		candidates:          candidates
		memory_hash:         a.memory_hash
		registry_hash:       a.registry_hash
		policy_hash:         a.policy_hash
	}
	if verdict != 'translate' { return decision }
	p := a.registry.policy
	if ambiguous || candidates.filter(it.reason == '').len != 1 || raw_probability < p.min_probability || index.kind != .number || !(index.n >= 0 && index.n < rows.len)
		|| index.n != int(index.n) || probability < p.min_probability || margin < p.min_margin {
		return error('Policy did not select an admissible candidate')
	}
	row := rows[int(index.n)]
	chosen := candidates[int(index.n)]
	if (owner != '' && chosen.target != owner) || row.blocked != '' || chosen.reason != '' || chosen.intent in p.denied
		|| probability != chosen.probability || (requested != 'auto' && chosen.protocol != requested) {
		return error('Policy exceeded the permitted request scope')
	}
	for b in row.choices {
		if b.protocol != chosen.protocol { continue }
		wire := render_wire(b, row.port)!
		// Different templates may collide after a registered port is substituted.
		check := recognize(wire, row.target, a.contracts[row.target.contract])!
		if check.len != 1 || check[0].binding != b || check[0].port != chosen.port {
			return a.reject('ambiguous_target_binding')
		}
		return Decision{
			...decision
			plan: Plan{
				source:          source.id
				source_contract: source.contract
				target:          chosen.target
				target_contract: chosen.contract
				intent:          chosen.intent
				port:            chosen.port
				outbound:        wire
				source_codec:    row.matched.binding.codec
				target_codec:    b.codec
			}
		}
	}
	return error('Policy selected an unavailable protocol')
}

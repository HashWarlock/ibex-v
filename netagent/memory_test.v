module netagent

import json2
import crypto.sha256
import math

fn vendor_data() (string, string) {
	return $embed_file('@VMODROOT/examples/network/vendors/registry.json').to_string(), $embed_file('@VMODROOT/examples/network/vendors/memory.json').to_string()
}

// Recompute an individual document's hash to distinguish a valid, changed
// graph from corrupt bytes. Production exports come from hashstack get.
fn modify_node(snapshot string, name string, before string, after string) !string {
	mut root := parse_object(snapshot)!
	mut nodes := root['nodes']!.as_array().clone()
	for i, child in nodes {
		mut fields := child.as_map().clone()
		if fields['source']!.str() != 'docs/network-memory/${name}.json' { continue }
		body := fields['data']!.as_map()['content']!.str()
		assert body.contains(before)
		fields['data'] = json2.Any({
			'content': json2.Any(body.replace(before, after))
		})
		fields.delete('hash')
		fields['hash'] = 'sha256:' + sha256.hexhash(json2.encode(fields))
		nodes[i] = fields
		root['nodes'] = nodes
		return json2.encode(root)
	}
	return error('Missing test graph node')
}

fn test_memory_rejects_corrupt_or_inconsistent_snapshots() ! {
	registry, memory := vendor_data()
	collision := registry.replace('gigabitethernet1/0/2', 'Gi1/0/1')
	if _ := new_agent_with_memory(collision, memory) {
		assert false, 'Conflicting IOS port aliases'
	}
	for bad in [memory.replace('iosxe', 'generic'), modify_node(memory, 'cat9', 'access', 'uplink')!,
		modify_node(memory, 'cat12', 'c9300@17.12.1', 'c9300@17.9.1')!,
		modify_node(memory, 'cat12', 'system.name:snmp', 'system.reboot:snmp')!,
		modify_node(memory, 'reviews', '"verified"', '"unknown"')!,
		modify_node(memory, 'reviews', '"correct": true', '"correct": null')!] {
		if _ := new_agent_with_memory(registry, bad) {
			assert false, 'Unexpected graph admission'
		}
	}
}

fn test_changes_to_graph_determine_the_owner_without_hardcoded_names() ! {
	registry, memory := vendor_data()
	mut graph := new_agent_with_memory(registry, memory)!
	mut plain := new_agent(registry)!
	swap := modify_node(modify_node(memory, 'cat9', 'access', 'uplink')!, 'cat12', 'uplink', 'access')!
	mut changed := new_agent_with_memory(registry, swap)!
	req := Request{ source: 'mx', targets: ['cat12', 'cat9'], request: Wire{ protocol: 'cli', command: 'show interfaces ge-0/0/0 terse' } }
	d := graph.translate(req)!
	assert d.plan?.target == 'cat9' && d.resolution == 'port_owner'
	assert d.candidates[0].reason == 'not_port_owner'
	assert plain.translate(req)!.decision == 'clarify'
	assert changed.translate(req)!.plan?.target == 'cat12'
	assert changed.memory_hash != graph.memory_hash
	// Only same-domain targets share their port ownership namespace.
	assert graph.translate(Request{ ...req, targets: ['cx', 'cat9'] })!.decision == 'clarify'
	// A disabled owner must never redirect the read to its peer.
	mut disabled := new_agent_with_memory(registry.replace_once('"enabled": true', '"enabled": false'), memory)!
	assert disabled.translate(req)!.decision == 'deny'
}

fn test_scoped_review_history_withholds_after_negative_feedback() ! {
	registry, memory := vendor_data()
	mut graph := new_agent_with_memory(registry, memory)!
	changed := modify_node(modify_node(memory, 'reviews', '"verified"', '"operator"')!, 'reviews', '"correct": true', '"correct": false')!
	mut low := new_agent_with_memory(registry, changed)!
	req := Request{ source: 'cat12', targets: ['mx'], to: 'snmp', request: Wire{ protocol: 'cli', command: 'show interfaces gigabitethernet1/0/3' } }
	ok := graph.translate(req)!
	assert ok.review_count == 4
	assert math.abs(ok.probability - (4 * ok.raw_probability + 4) / 8) < 1e-10
	miss := low.translate(req)!
	assert miss.decision == 'clarify' && miss.plan == none
	assert miss.raw_probability == ok.raw_probability
	assert math.abs(miss.probability - 0.5 * miss.raw_probability) < 1e-10
	elsewhere := low.translate(Request{ ...req, targets: ['cx'] })!
	assert elsewhere.review_count == 0 && elsewhere.probability == elsewhere.raw_probability
	// Positive reviews cannot promote a raw score beneath the operator floor.
	mut strict := new_agent_with_memory(registry.replace('0.78', '0.96'), memory)!
	assert strict.translate(req)!.decision == 'clarify'
}

fn test_operator_review_is_a_non_mutating_proposal() ! {
	registry, memory := vendor_data()
	mut a := new_agent_with_memory(registry, memory)!
	req := Request{ source: 'mx', targets: ['cx'], to: 'api', request: Wire{ protocol: 'cli', command: 'show version' } }
	before := a.translate(req)!
	proposal := a.propose_review(req, 'lab-reviewer', false)!
	assert a.translate(req)! == before
	assert !proposal.contains('show version')
	node := checked_document(parse_object(memory)!['nodes']!.as_array().filter(it.as_map()['source']!.str().ends_with('reviews.json'))[0])!
	updated := modify_node(memory, 'reviews', node.data['content'], proposal)!
	mut low := new_agent_with_memory(registry, updated)!
	assert low.translate(req)!.decision == 'clarify'
	good := a.propose_review(req, 'lab-reviewer', true)!
	mut higher := new_agent_with_memory(registry, modify_node(memory, 'reviews', node.data['content'], good)!)!
	if _ := higher.propose_review(req, 'other', true) {
		assert false, 'Duplicate review accepted'
	}
	assert higher.translate(req)!.probability > before.probability
}

module netagent

import os

fn test_oper_codecs_preserve_all_statuses() ! {
	names := ['up', 'down', 'testing', 'unknown', 'dormant', 'notPresent', 'lowerLayerDown']
	for i, name in names {
		code := (i + 1).str()
		lower := convert_reply(code, 'oper_code', 'oper_lower')!
		assert lower.value == name.to_lower()
		upper := convert_reply(lower.value, 'oper_lower', 'oper_upper')!
		assert upper.value == name.to_upper()
		back := convert_reply(upper.value, 'oper_upper', 'oper_code')!
		assert back == Reply{ raw: name.to_upper(), normalized: name, value: code }
	}
}

fn test_numeric_codecs_preserve_precision() ! {
	assert convert_reply('18446744073709551615', 'uint', 'uint')!.value == '18446744073709551615'
	assert convert_reply('00042', 'uint', 'uint')!.normalized == '42'
	for ticks, seconds in {
		'0':          '0'
		'1':          '0.01'
		'10':         '0.1'
		'100':        '1'
		'1000':       '10'
		'123':        '1.23'
		'4294967295': '42949672.95'
	} {
		result := convert_reply(ticks, 'ticks', 'seconds')!
		assert result == Reply{ raw: ticks, normalized: ticks, value: seconds }
		assert convert_reply(result.value, 'seconds', 'ticks')!.value == ticks
	}
	assert convert_reply('1.00', 'seconds', 'seconds')!.value == '1'
	assert convert_reply('0.10', 'seconds', 'seconds')!.value == '0.1'
	assert convert_reply('switch 10', 'text', 'text')!.value == 'switch 10'
}

fn test_bad_target_values_fail_closed() {
	for input in [
		['UP', 'oper_lower', 'oper_code'],
		['up', 'oper_upper', 'oper_code'],
		['8', 'oper_code', 'oper_lower'],
		['01', 'oper_code', 'oper_lower'],
		['1', 'oper_code', 'uint'],
		['0.005', 'seconds', 'ticks'],
		['', 'seconds', 'ticks'],
		['00.-1', 'seconds', 'ticks'],
		['1.2.3', 'seconds', 'ticks'],
		['2.', 'seconds', 'ticks'],
		['.01', 'seconds', 'ticks'],
		['42949672.96', 'seconds', 'ticks'],
		['4294967296', 'ticks', 'seconds'],
		['18446744073709551616', 'uint', 'uint'],
		['-1', 'uint', 'uint'],
		['+1', 'uint', 'uint'],
		['1e9', 'uint', 'uint'],
		['1.5', 'uint', 'uint'],
		['', 'uint', 'uint'],
		['x\ny', 'text', 'text'],
		['x'.repeat(4097), 'text', 'text'],
		['\xff', 'text', 'text'],
		['x', 'text', 'uint'],
		['x', 'invalid', 'invalid'],
	] {
		convert_reply(input[0], input[1], input[2]) or { continue }
		assert false, 'Accepted invalid response ${input}'
	}
}

fn test_fixtures_require_exact_target_contract_and_request() ! {
	entry := '{"target":"edge-a","contract":"atlas@2.0","request":{"protocol":"api","method":"GET","path":"/v2/name"},"value":"A"}'
	updated := entry.replace('atlas@2.0', 'atlas@2.1').replace('"A"', '"B"')
	wire := Wire{ protocol: 'api', method: 'GET', path: '/v2/name' }
	mut transport := fixtures('{"responses":[${entry},${updated}]}')!
	assert transport.send('edge-a', 'atlas@2.0', wire)! == 'A'
	assert transport.send('edge-a', 'atlas@2.1', wire)! == 'B'
	if _ := transport.send('edge-b', 'atlas@2.0', wire) {
		assert false
	}
	if _ := transport.send('edge-a', 'atlas@1.0', wire) {
		assert false
	}
	if _ := transport.send('edge-a', 'atlas@2.0', Wire{ ...wire, path: '/v2/Name' }) {
		assert false
	}
	for bad in [
		'{"responses":[${entry},${entry}]}',
		'{"responses":[${entry.replace('"A"', '1')}]}',
		'{"responses":[${entry.replace('"A"', '"bad\\nvalue"')}]}',
		'{"responses":[${entry.replace('edge-a', '')}]}',
		'{"responses":[${entry.replace('"contract":"atlas@2.0",', '')}]}',
		'{"responses":[${entry.replace('atlas@2.0', 'atlas')}]}',
		'{"responses":[${entry.replace('atlas@2.0', 'atlas@*')}]}',
		'{"responses":[${entry.replace('GET', 'POST')}]}',
		'{"responses":{}}',
	] {
		fixtures(bad) or { continue }
		assert false, 'Accepted malformed fixture'
	}
}

struct RecordingTransport {
	installed string = 'atlas@2.0'
mut:
	calls int
	fail  bool
}

fn (mut t RecordingTransport) send(target string, contract string, wire Wire) !string {
	assert target == 'edge-new'
	assert contract == 'atlas@2.0'
	assert wire == Wire{ protocol: 'api', method: 'GET', path: '/v2/interfaces/xe1/oper-state' }
	if contract != t.installed {
		return error('Installed firmware does not match the target contract')
	}
	t.calls++
	if t.fail {
		return error('adapter error with private connection details')
	}
	return 'UP'
}

fn test_forward_uses_the_rendered_request_only_when_authorized() ! {
	dir := os.join_path(@VMODROOT, 'examples', 'network')
	mut a := new_agent(os.read_file(os.join_path(dir, 'registry.json'))!)!
	mut transport := fixtures(os.read_file(os.join_path(dir, 'responses.json'))!)!
	req := Request{
		source:  'edge-old'
		targets: ['edge-new']
		to:      'api'
		request: Wire{ protocol: 'snmp', operation: 'GET', oid: '1.3.6.1.2.1.2.2.1.8.1' }
	}
	result := a.forward(req, mut transport)!
	assert result.decision.decision == 'translate'
	assert result.reply? == Reply{ raw: 'UP', normalized: 'up', value: '1' }
	mut stale := RecordingTransport{ installed: 'atlas@1.0' }
	if _ := a.forward(req, mut stale) {
		assert false, 'Dispatched a read against a stale firmware contract'
	}
	assert stale.calls == 0
	mut recording := RecordingTransport{}
	a.forward(req, mut recording)!
	assert recording.calls == 1
	denied := a.forward(Request{ ...req, request: Wire{ ...req.request, oid: '1.3.6.1.2.1.1.4.0' } }, mut recording)!
	assert denied.decision.decision == 'deny'
	assert denied.reply == none
	tie := a.forward(Request{ ...req, targets: ['edge-new', 'edge-peer'] }, mut recording)!
	assert tie.decision.decision == 'clarify'
	assert tie.reply == none
	assert recording.calls == 1
	recording.fail = true
	if _ := a.forward(req, mut recording) {
		assert false, 'Adapter failure incorrectly treated as a successful exchange'
	} else {
		assert err.msg() == 'Target read failed'
	}
	assert recording.calls == 2
}

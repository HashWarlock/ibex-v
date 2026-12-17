module netagent

import json2

fn vendor_request(wire Wire, id string) Request {
	return Request{ source: id, targets: ['target'], request: wire }
}

fn vendor_input(wire Wire, id string, dialect string) !Wire {
	registry := parse_registry($embed_file('@VMODROOT/examples/network/vendors/registry.json').to_string())!
	device := registry.devices.filter(it.id == id)[0]
	contract := registry.contracts.filter(it.id == device.contract)[0]
	request := vendor_request(wire, id)
	text := parse_request(json2.encode(request))!
	assert text == request
	return normalize_read(request, device, contract, dialect)!.request
}

fn dialect_cli(command string) Wire {
	return Wire{ protocol: 'cli', command: command }
}

fn dialect_api(path string) Wire {
	return Wire{ protocol: 'api', method: 'GET', path: path }
}

fn test_vendor_read_aliases_are_contract_bound() ! {
	for command in ['SHOW INTERFACES Gi3/0/2', 'show interfaces GigabitEthernet3/0/2',
		'show int gi3/0/2'] {
		assert vendor_input(dialect_cli(command), 'cat12', 'iosxe')! == dialect_cli('show interfaces gigabitethernet3/0/2')
	}
	for command in ['show int GigabitEthernet3/0/2 cou', 'show inter gi3/0/2 count',
		'Show  INTERF Gi3/0/2  COUNTERS'] {
		assert vendor_input(dialect_cli(command), 'cat12', 'iosxe')! == dialect_cli('show interfaces gigabitethernet3/0/2 counters')
	}
	prefix := '/restconf/data/ietf-interfaces:interfaces-state/interface=GigabitEthernet1%2f0%2F2/'
	assert vendor_input(dialect_api(prefix + 'oper-status'), 'cat9', 'iosxe')! == dialect_cli('show interfaces gigabitethernet1/0/2')
	assert vendor_input(dialect_api(prefix + 'statistics/in-octets'), 'cat9', 'iosxe')! == dialect_cli('show interfaces gigabitethernet1/0/2 counters')
	for command in ['show interfaces ge-3/0/2 extensive', 'show interfaces statistics ge-3/0/2'] {
		assert vendor_input(dialect_cli(command), 'mx', 'junos')! == dialect_cli('show interfaces ge-3/0/2 detail')
	}
	aruba := '/rest/v10.13/system'
	assert vendor_input(dialect_api(aruba + '?attributes=hostname'), 'cx', 'aoscx')! == dialect_api(aruba)
	assert vendor_input(dialect_api(aruba + '/interfaces/1%2F1%2F2?attributes=link_state'), 'cx', 'aoscx')! == dialect_cli('show interface 1/1/2')
	assert vendor_input(dialect_api(aruba + '/interfaces/1%2f1%2F2?attributes=statistics.rx_bytes'), 'cx', 'aoscx')! == dialect_cli('show interface 1/1/2 statistics')
	for cmd in ['/system/identity/print', '/system identity print'] {
		assert vendor_input(dialect_cli(cmd), 'ros25', 'routeros')! == dialect_api('/rest/system/identity')
	}
	for query in ['running', 'running,name', 'mtu,type,name,running'] {
		assert vendor_input(dialect_api('/rest/interface/ether2?.proplist=' + query), 'ros26', 'routeros')! == dialect_api('/rest/interface/ether2')
	}
	// Original, unregistered API path still goes to normal source authorization.
	assert vendor_input(dialect_api(aruba), 'cat9', 'iosxe')! == dialect_api(aruba)
}

fn test_vendor_inbound_extensions_never_expand_adapter_grammar() ! {
	for w in [dialect_cli('/system/identity/print'),
		dialect_api('/rest/interface/ether1?.proplist=running'),
		dialect_api('/rest/v10.13/system/interfaces/1%2F1%2F1'),
		dialect_api('/restconf/data/ietf-interfaces:interfaces-state/interface=Gi1%2F0%2F2/oper-status')] {
		validate_request(vendor_request(w, 'test'))!
		raw := json2.decode[json2.Any](json2.encode(w))!
		if _ := parse_wire(raw) {
			assert false, 'Accepted vendor input as a fixture or outbound read'
		}
		if _ := vendor_input(w, 'cat12', '') {
			assert false, 'Accepted alias outside dialect'
		}
	}
}

fn test_vendor_negative_selectors_and_mixed_requests() {
	rest := '/restconf/data/ietf-interfaces:interfaces-state/interface='
	aos := '/rest/v10.13/system'
	ros := '/rest/interface/ether1?.proplist='
	for path in [
		rest + 'Gi1%2F1%2F1/admin-status',
		rest + 'oper-status',
		rest + 'Gi1/1/1/oper-status',
		rest + 'Gi1%252F1/oper-status',
		rest + 'Gi1%2f..%2F1/oper-status',
		rest + 'Gi1%2F1/oper-status?x=1',
		aos + '?attributes=hostname&x=1',
		aos + '/interfaces/1%2F1%2F2?attributes=admin_state',
		aos + '/interfaces/1%2F1%2F2?attributes=link_state&attributes=hostname',
		aos + '/interfaces/1%2F1%2F2?attributes=link_state#bad',
		ros + 'running,running',
		ros + 'name',
		ros + 'running,',
		ros + 'running&cmd=other',
		ros + 'running,sensitive',
		ros + 'running?.proplist=running',
	] {
		if _ := parse_request(json2.encode(vendor_request(dialect_api(path), 'test'))) {
			assert false, path
		}
	}
	good := dialect_api(ros + 'running')
	for w in [Wire{ ...good, method: 'PATCH' }, Wire{ ...good, command: 'show foo' },
		Wire{ ...good, operation: 'GET' }, Wire{ ...good, oid: '1.2.3' },
		dialect_cli('/system/identity/print\n/system/identity/print'),
		dialect_cli('/system/identity/set'), dialect_cli('/system/identity/print extra')] {
		validate_request(vendor_request(w, 'test')) or { continue }
		assert false, 'Unsafe native request accepted'
	}
}

fn test_vendor_unknown_port_wrong_version_and_ambiguous_alias() ! {
	for w in [dialect_api('/rest/v10.14/system?attributes=hostname'),
		dialect_api('/rest/v10.13/system/interfaces/1%2F1%2F300')] {
		if _ := vendor_input(w, 'cx', 'aoscx') {
			assert false, 'Unknown port or API version'
		}
	}
	if _ := vendor_input(dialect_cli('/system/identity/print'), 'mx', 'routeros') {
		assert false, 'Missing binding'
	}
	if _ := vendor_input(dialect_cli('show interfaces ge-3/0/2.0 extensive'), 'mx', 'junos') {
		assert false, 'Logical subunit'
	}
	if _ := vendor_input(dialect_cli('show int gi9/9/9'), 'cat9', 'iosxe') {
		assert false, 'Unregistered interface'
	}
	registry := parse_registry($embed_file('@VMODROOT/examples/network/vendors/registry.json').to_string())!
	device := registry.devices.filter(it.id == 'cat9')[0]
	contract := registry.contracts.filter(it.id == device.contract)[0]
	req := vendor_request(dialect_cli('show int Gi1/0/1 cou'), 'cat9')
	// A distinct registered keyword sharing the prefix must remain ambiguous.
	mut bindings := contract.bindings.clone()
	bindings << Binding{ intent: 'other.read', protocol: 'cli', pattern: 'show interfaces {port} count-mode', codec: 'text' }
	conflict := Contract{ ...contract, bindings: bindings }
	checked := normalize_read(req, device, conflict, 'iosxe')!
	assert recognize(checked.request, device, conflict)!.len == 2
	mut ports := device.ports.clone()
	ports << Port{ logical: 'other', cli: 'gi1/0/1', api: 'other', snmp: '105' }
	if _ := normalize_read(req, Device{ ...device, ports: ports }, contract, 'iosxe') {
		assert false, 'Nonunique IOS port alias accepted'
	}
}

// No evaluation device, contract ID, port token, or OID is used here.
fn test_graph_dialect_transfers_to_a_new_inventory() ! {
	contract := Contract{
		id:       'lab-switch@19.1'
		bindings: [
			Binding{ protocol: 'cli', intent: 'interface.status', pattern: 'show interface {port}', codec: 'oper_lower' },
			Binding{ protocol: 'api', intent: 'system.name', pattern: '/rest/v19.01/system', codec: 'text' },
		]
	}
	device := Device{
		id:        'other-switch'
		contract:  contract.id
		protocols: ['cli', 'api']
		ports:     [Port{ logical: 'backhaul', cli: '3/4/55', api: 'otherkey', snmp: '550' }]
	}
	req := vendor_request(dialect_api('/rest/v19.01/system/interfaces/3%2F4%2f55?attributes=link_state'), device.id)
	read := normalize_read(req, device, contract, 'aoscx')!
	assert read.request == dialect_cli('show interface 3/4/55')
	recognized := recognize(read.request, device, contract)!
	assert recognized.len == 1 && recognized[0].port == 'backhaul'
	if _ := normalize_read(req, device, contract, 'iosxe') {
		assert false, 'Mismatched graph dialect'
	}
	if _ := normalize_read(req, device, Contract{ ...contract, id: 'lab-switch@19.2' }, 'aoscx') {
		assert false, 'Mismatched contract'
	}
}

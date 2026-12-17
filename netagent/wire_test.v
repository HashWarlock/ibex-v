module netagent

fn wire_fixture() (Device, Contract) {
	device := Device{ ports: [Port{ logical: 'uplink', cli: 'Gi0/1', api: 'port1', snmp: '101' }] }
	contract := Contract{
		bindings: [
			Binding{ intent: 'interface.state', protocol: 'cli', pattern: 'show interface {port} state' },
			Binding{ intent: 'interface.stats', protocol: 'cli', pattern: 'show interface {port} statistics' },
			Binding{ intent: 'interface.state', protocol: 'api', pattern: '/v1/ports/{port}/state' },
			Binding{ intent: 'interface.state', protocol: 'snmp', pattern: '1.3.6.1.2.1.2.2.1.8.{port}' },
			Binding{ intent: 'system.name', protocol: 'cli', pattern: 'show name' },
			Binding{ intent: 'system.namespace', protocol: 'cli', pattern: 'show namespace' },
		]
	}
	return device, contract
}

fn test_wire_exact_and_partial_cli_commands() ! {
	device, contract := wire_fixture()
	matches := recognize(Wire{ protocol: 'cli', command: '  SHOW\tinterface Gi0/1  STATE ' }, device, contract)!
	assert matches.len == 1
	assert matches[0].quality == 1.0
	assert matches[0].port == 'uplink'
	assert matches[0].binding.intent == 'interface.state'
	ambiguous := recognize(Wire{ protocol: 'cli', command: 'show int Gi0/1 sta' }, device, contract)!
	assert ambiguous.len == 2
	assert ambiguous[0].quality == 0.9 * 0.9
	assert ambiguous[1].quality == 0.9 * 0.9
	// Do not assign weight to a longer command when the literal match exists.
	literal := recognize(Wire{ protocol: 'cli', command: 'show name' }, device, contract)!
	assert literal.len == 1 && literal[0].binding.intent == 'system.name'
	assert literal[0].port == ''
	for command in ['show interface Gi0/1', 'show interface Gi0/1 state all', 'show i Gi0/1 sta',
		'show interface gi0/1 state', 'show interface Gi0/2 state'] {
		assert recognize(Wire{ protocol: 'cli', command: command }, device, contract)!.len == 0
	}
}

fn test_wire_versions_remap_registered_ports_only() ! {
	device, contract := wire_fixture()
	target := Port{ logical: 'uplink', cli: 'eth2/4', api: 'xe-9', snmp: '107' }
	for req in [
		Wire{ protocol: 'snmp', operation: 'GET', oid: '.1.3.6.1.2.1.2.2.1.8.101' },
		Wire{ protocol: 'api', method: 'GET', path: '/v1/ports/port1/state' },
		Wire{ protocol: 'cli', command: 'show interface Gi0/1 state' },
	] {
		matches := recognize(req, device, contract)!
		assert matches.len == 1 && matches[0].port == target.logical
		assert matches[0].binding.intent == 'interface.state'
		assert matches[0].quality == 1.0
	}
	assert render_wire(contract.bindings[0], target)! == Wire{ protocol: 'cli', command: 'show interface eth2/4 state' }
	assert render_wire(contract.bindings[2], target)! == Wire{ protocol: 'api', method: 'GET', path: '/v1/ports/xe-9/state' }
	assert render_wire(contract.bindings[3], target)! == Wire{ protocol: 'snmp', operation: 'GET', oid: '1.3.6.1.2.1.2.2.1.8.107' }
	assert render_wire(contract.bindings[4], Port{})!.command == 'show name'
	for unknown in [
		Wire{ protocol: 'api', method: 'GET', path: '/v1/ports/Port1/state' },
		Wire{ protocol: 'api', method: 'GET', path: '/v1/ports/port1/sta' },
		Wire{ protocol: 'snmp', operation: 'GET', oid: '1.3.6.1.2.1.2.2.1.8.10' },
	] {
		assert recognize(unknown, device, contract)!.len == 0
	}
}

fn test_wire_invalid_templates_and_mappings() ! {
	device, contract := wire_fixture()
	validate_port(device.ports[0])!
	for b in contract.bindings {
		validate_binding(b, Intent{ port: b.intent.starts_with('interface.') })!
	}
	for bad in [
		Binding{ protocol: 'cli', pattern: 'delete interface {port}' },
		Binding{ protocol: 'cli', pattern: 'SHOW interface {port}' },
		Binding{ protocol: 'cli', pattern: 'show interface {port} {port}' },
		Binding{ protocol: 'cli', pattern: 'show  interface {port}' },
		Binding{ protocol: 'cli', pattern: 'show Gi{port}' },
		Binding{ protocol: 'cli', pattern: 'show interface status' },
		Binding{ protocol: 'api', pattern: '/v1/{port}/../config' },
		Binding{ protocol: 'api', pattern: '/v1/port-{port}' },
		Binding{ protocol: 'snmp', pattern: '1.3.6.{port}.{port}' },
		Binding{ protocol: 'snmp', pattern: '1.3.6.2{port}' },
		Binding{ protocol: 'snmp', pattern: '.1.3.6.{port}' },
	] {
		validate_binding(bad, Intent{ port: true }) or { continue }
		assert false, 'Accepted unsafe or incomplete binding'
	}
	for b in contract.bindings.filter(it.pattern.contains('{port}')) {
		validate_binding(b, Intent{ port: false }) or { continue }
		assert false, 'A device-wide binding should reject a port marker'
	}
	for bad in [
		Port{},
		Port{ ...device.ports[0], logical: '' },
		Port{ ...device.ports[0], cli: 'eth0;show' },
		Port{ ...device.ports[0], api: 'a/b' },
		Port{ ...device.ports[0], snmp: '01' },
		Port{ ...device.ports[0], snmp: '0' },
	] {
		render_wire(contract.bindings[0], bad) or { continue }
		assert false, 'Rendered with invalid port mapping'
	}
}

fn test_wire_rejects_unsafe_and_mixed_protocol_input() {
	mut invalid := [
		Wire{ protocol: 'snmp', operation: 'SET', oid: '1.3.6' },
		Wire{ protocol: 'api', method: 'POST', path: '/v2/ports' },
		Wire{ protocol: 'api', method: 'GET', path: '/v1', operation: 'GET' },
		Wire{ protocol: 'cli', command: 'show state', path: '/v1' },
		Wire{ protocol: 'snmp', operation: 'GET', oid: '1.3.6', command: 'show version' },
		Wire{ protocol: 'telnet', command: 'show version' },
	]
	for cmd in ['show name; get name', 'show name | shell', 'show name\nget name', 'show name\r',
		'show ' + 'name '.repeat(32), 'show ' + 'a'.repeat(129), 'show ' + ' '.repeat(512) + 'name',
		'show name\x00', 'sh name', 'show $HOME', 'show user:password', 'show --help',
		'configure terminal'] {
		invalid << Wire{ protocol: 'cli', command: cmd }
	}
	for path in ['/v1/../name', '/v1//name', '/../x', '//host/x', '/v1/name?secret=x', '/v1/port%2Fname',
		'https://user:secret@mgmt/v1', '/v1/ports/', '/v1/ports/{port}'] {
		invalid << Wire{ protocol: 'api', method: 'GET', path: path }
	}
	for oid in ['1.3.-1', '1.3.4.', '..1.3', '1.3.01', 'iso.3.6', '3.3.6', '1.40.1', '1.3.4294967296',
		'1' + '.3'.repeat(128)] {
		invalid << Wire{ protocol: 'snmp', operation: 'GET', oid: oid }
	}
	for wire in invalid {
		validate_wire(wire) or {
			assert !err.msg().contains('secret')
			continue
		}
		assert false, 'Accepted unsafe input: ${wire}'
	}
}

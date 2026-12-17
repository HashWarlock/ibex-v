module netagent

const registry_fixture = '{
	"schema":1,
	"policy":{"min_probability":0.8,"min_margin":0.2,"unknown_weight":0.05,"denied":[]},
	"intents":[
		{"id":"interface.status","kind":"oper","port":true},
		{"id":"system.contact","kind":"text","port":false},
		{"id":"system.name","kind":"text","port":false}
	],
	"contracts":[
		{"id":"atlas@1.0","bindings":[
			{"intent":"interface.status","protocol":"cli","pattern":"show interface {port} status","codec":"oper_lower"},
			{"intent":"system.name","protocol":"api","pattern":"/system/name","codec":"text"}
		]},
		{"id":"atlas@2.0","bindings":[
			{"intent":"interface.status","protocol":"snmp","pattern":"1.3.6.1.2.1.2.2.1.8.{port}","codec":"oper_code"}
		]}
	],
	"routes":[{"from":"atlas@1.0","to":"atlas@2.0","allow":["interface.status"]}],
	"devices":[
		{"id":"edge-old","contract":"atlas@1.0","enabled":true,"prior":1,
		 "protocols":["cli","api"],"allow":["interface.status","system.name"],
		 "ports":[{"logical":"uplink","cli":"Gi0/1","api":"1","snmp":"101"}]},
		{"id":"edge-new","contract":"atlas@2.0","enabled":false,"prior":0.4,
		 "protocols":["snmp"],"allow":["interface.status"],
		 "ports":[{"logical":"uplink","cli":"Eth3","api":"3","snmp":"103"}]}
	]
}'

fn test_registry_preserves_exact_versions_and_protocol_order() ! {
	registry := parse_registry(registry_fixture)!
	assert registry.routes.len == 1
	assert registry.routes[0].to == 'atlas@2.0'
	assert registry.devices[0].protocols == ['cli', 'api']
	assert registry.devices[0].prior == 1
	assert !registry.devices[1].enabled
	self := parse_registry(registry_fixture.replace('"to":"atlas@2.0"', '"to":"atlas@1.0"'))!
	assert self.routes[0].to == self.routes[0].from
	empty := parse_registry(registry_fixture.replace('{"from":"atlas@1.0","to":"atlas@2.0","allow":["interface.status"]}', ''))!
	assert empty.routes.len == 0
}

fn invalid_registry(before string, after string) {
	assert registry_fixture.contains(before)
	parse_registry(registry_fixture.replace(before, after)) or { return }
	assert false, 'accepted replacement ${before} -> ${after}'
}

fn test_registry_requires_explicit_well_typed_fields() {
	invalid_registry('"schema":1', '"schema":2')
	invalid_registry('"schema":1', '"schema":"1"')
	invalid_registry('"schema":1', '"schema":1.5')
	invalid_registry('"schema":1', '"schema":2,"schema":1')
	invalid_registry('"schema":1', '"schema":1,"extra":true')
	invalid_registry(',"denied":[]', '')
	invalid_registry('"denied":[]', '"denied":null')
	invalid_registry('"port":false', '"port":0')
	invalid_registry('"enabled":false,', '')
	invalid_registry('"enabled":true', '"enabled":false,"enabled":true')
	invalid_registry('"enabled":true', '"enabled":"true"')
	invalid_registry('"prior":1', '"prior":"1"')
	invalid_registry('"codec":"text"', '"codec":"text","method":"POST"')
	invalid_registry('"snmp":"101"', '"snmp":"101","extra":0')
	invalid_registry('"snmp":"101"', '"snmp":101')
	invalid_registry('"schema":1', ' '.repeat(1_048_576) + '"schema":1')
}

fn test_registry_rejects_invalid_policy_or_identity() {
	invalid_registry('"min_probability":0.8', '"min_probability":0.5')
	invalid_registry('"min_margin":0.2', '"min_margin":0')
	invalid_registry('"unknown_weight":0.05', '"unknown_weight":1.1')
	invalid_registry('"prior":1', '"prior":0')
	invalid_registry('"denied":[]', '"denied":["typo"]')
	invalid_registry('"denied":[]', '"denied":["system.name","system.name"]')
	invalid_registry('edge-old', 'edge-new')
	invalid_registry('edge-old', '../edge-old')
	invalid_registry('atlas@1.0', 'atlas@*')
	invalid_registry('atlas@1.0', 'atlas@2.0')
	invalid_registry('system.name', 'interface.status')
}

fn test_registry_rejects_invalid_bindings_routes_and_device_grants() {
	invalid_registry('"codec":"text"}', '"codec":"text"},{"intent":"system.name","protocol":"api","pattern":"/other","codec":"text"}')
	invalid_registry('"codec":"text"}', '"codec":"text"},{"intent":"system.contact","protocol":"api","pattern":"/system/name","codec":"text"}')
	invalid_registry('oper_lower', 'ticks')
	invalid_registry('show interface {port} status', 'show interface status')
	invalid_registry('show interface {port} status', 'show {port}; reload')
	invalid_registry('"to":"atlas@2.0"', '"to":"atlas@2.1"')
	invalid_registry('"to":"atlas@2.0","allow":["interface.status"]', '"to":"atlas@2.0","allow":["system.name"]')
	route := '{"from":"atlas@1.0","to":"atlas@2.0","allow":["interface.status"]}'
	invalid_registry(route, '${route},${route}')
	invalid_registry('"contract":"atlas@1.0"', '"contract":"atlas@3.0"')
	invalid_registry('["cli","api"]', '["api"]')
	invalid_registry('["cli","api"]', '["api","cli","api"]')
	invalid_registry('["cli","api"]', '["cli","api","ssh"]')
	invalid_registry('["interface.status","system.name"]', '[]')
	invalid_registry('["interface.status","system.name"]', '["unknown"]')
	invalid_registry('"snmp":"101"', '"snmp":"0"')
	invalid_registry('"snmp":"101"}', '"snmp":"101"},{"logical":"downlink","cli":"Gi0/2","api":"2","snmp":"101"}')
}

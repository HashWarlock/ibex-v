module netagent

import os

struct MatrixRead {
	wire  Wire
	codec string
}

fn matrix_cli(command string, codec string) MatrixRead {
	return MatrixRead{Wire{ protocol: 'cli', command: command }, codec}
}

fn matrix_api(path string, codec string) MatrixRead {
	return MatrixRead{Wire{ protocol: 'api', method: 'GET', path: path }, codec}
}

fn matrix_snmp(oid string, codec string) MatrixRead {
	return MatrixRead{Wire{ protocol: 'snmp', operation: 'GET', oid: oid }, codec}
}

// Every literal read is both an inbound example and an independent expectation
// for the reverse direction. Never feed an actual plan back as the test oracle.
fn check_matrix(mut agent Agent, intent string, port string, old []MatrixRead, current []MatrixRead) ! {
	devices := ['edge-old', 'edge-new']
	contracts := ['atlas@1.0', 'atlas@2.0']
	versions := [old, current]
	for i, reads in versions {
		j := 1 - i
		for src in reads {
			for dst in versions[j] {
				req := Request{
					source:  devices[i]
					targets: [devices[j]]
					to:      dst.wire.protocol
					request: src.wire
				}
				decision := agent.translate(req)!
				assert decision.decision == 'translate', '${req}: ${decision.reason}'
				plan := decision.plan or { return error('Missing plan for ${req}') }
				assert plan == Plan{
					source:          devices[i]
					source_contract: contracts[i]
					target:          devices[j]
					target_contract: contracts[j]
					intent:          intent
					port:            port
					outbound:        dst.wire
					source_codec:    src.codec
					target_codec:    dst.codec
				}, '${req}'
			}
		}
	}
}

fn test_atlas_bidirectional_protocol_matrix() ! {
	text := os.read_file(os.join_path(@VMODROOT, 'examples', 'network', 'registry.json'))!
	mut agent := new_agent(text)!
	check_matrix(mut agent, 'interface.status', 'uplink', [
		matrix_cli('show interface eth1 status', 'oper_lower'),
		matrix_api('/v1/ports/1/state', 'oper_lower'),
		matrix_snmp('1.3.6.1.2.1.2.2.1.8.1', 'oper_code'),
	], [
		matrix_cli('display port xe1/1 state', 'oper_lower'),
		matrix_api('/v2/interfaces/xe1/oper-state', 'oper_upper'),
		matrix_snmp('1.3.6.1.2.1.2.2.1.8.101', 'oper_code'),
	])!
	check_matrix(mut agent, 'interface.in_octets', 'access', [
		matrix_cli('show interface eth2 statistics', 'uint'),
		matrix_api('/v1/ports/2/rx', 'uint'),
		matrix_snmp('1.3.6.1.2.1.31.1.1.1.6.2', 'uint'),
	], [
		matrix_cli('display port xe1/2 rx-octets', 'uint'),
		matrix_api('/v2/interfaces/xe2/in-octets', 'uint'),
		matrix_snmp('1.3.6.1.2.1.31.1.1.1.6.102', 'uint'),
	])!
	check_matrix(mut agent, 'system.uptime', '', [
		matrix_cli('show system uptime', 'seconds'),
		matrix_api('/v1/system/uptime', 'seconds'),
		matrix_snmp('1.3.6.1.2.1.1.3.0', 'ticks'),
	], [
		matrix_cli('display uptime', 'seconds'),
		matrix_api('/v2/chassis/uptime', 'seconds'),
		matrix_snmp('1.3.6.1.2.1.1.3.0', 'ticks'),
	])!
	check_matrix(mut agent, 'system.name', '', [
		matrix_cli('show system name', 'text'),
		matrix_api('/v1/system/name', 'text'),
		matrix_snmp('1.3.6.1.2.1.1.5.0', 'text'),
	], [
		matrix_cli('display hostname', 'text'),
		matrix_api('/v2/chassis/hostname', 'text'),
		matrix_snmp('1.3.6.1.2.1.1.5.0', 'text'),
	])!
}

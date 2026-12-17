// Evaluation oracle. These are complete sample reads transcribed or adapted
// from the references in examples/network/vendors/sources.json. Never import
// the registry, matcher, policy or an agent prediction to manufacture a label.
const name = 'system.name', status = 'interface.status', octets = 'interface.in_octets';
const cli = command => ({ protocol: 'cli', command });
const api = path => ({ protocol: 'api', method: 'GET', path });
const snmp = oid => ({ protocol: 'snmp', operation: 'GET', oid });
const sysName = snmp('1.3.6.1.2.1.1.5.0');
const device = {
  cat9: ['Cisco', 'c9300@17.9.1'],
  cat12: ['Cisco', 'c9300@17.12.1'],
  mx: ['Juniper', 'mx480@24.4R1.9'],
  cx: ['Aruba', 'cx6200@10.13'],
  ros25: ['MikroTik', 'hap-ax2@7.25'],
  ros26: ['MikroTik', 'hap-ax2@7.26'],
};

const reads = [];
function sample(id, intent, port, value, ...wires) {
  for (const wire of wires) {
    const numeric = wire.protocol === 'snmp';
    const codec = intent === name ? 'text' : intent === octets ? 'uint' :
      numeric ? 'oper_code' : 'oper_lower';
    const raw = codec === 'oper_code' ? {up:'1', down:'2'}[value] : value;
    reads.push({id, intent, port, wire, value, raw, codec});
  }
}

// Values at the adapter boundary. For example Junos Link down with Admin up
// projects to "down". Raw screen scraping is outside the agent's interface.
sample('cat9', name, '', 'cupertino-lab', sysName);
sample('cat12', name, '', 'dublin-lab', sysName);
sample('mx', name, '', 'mx480-a', cli('show version'), api('/rpc/get-software-information'), sysName);
sample('cx', name, '', 'cx6200-lab', cli('show hostname'), api('/rest/v10.13/system'), sysName);
sample('ros25', name, '', 'branch-office-1', api('/rest/system/identity'), sysName);
sample('ros26', name, '', 'Riga-Office-GW', api('/rest/system/identity'), sysName);

sample('cat9', status, 'uplink', 'up', cli('show interfaces gigabitethernet1/0/1'), snmp('1.3.6.1.2.1.2.2.1.8.101'));
sample('cat9', status, 'access', 'down', cli('show interfaces gigabitethernet1/0/2'), snmp('1.3.6.1.2.1.2.2.1.8.102'));
sample('cat12', status, 'uplink', 'down', cli('show interfaces gigabitethernet3/0/2'), snmp('1.3.6.1.2.1.2.2.1.8.302'));
sample('cat12', status, 'access', 'up', cli('show interfaces gigabitethernet1/0/3'), snmp('1.3.6.1.2.1.2.2.1.8.103'));
sample('mx', status, 'uplink', 'up', cli('show interfaces ge-3/0/2 terse'), snmp('1.3.6.1.2.1.2.2.1.8.35'));
sample('mx', status, 'access', 'down', cli('show interfaces ge-0/0/0 terse'), snmp('1.3.6.1.2.1.2.2.1.8.47'));
sample('cx', status, 'uplink', 'up', cli('show interface 1/1/1'), snmp('1.3.6.1.2.1.2.2.1.8.11'));
sample('cx', status, 'access', 'down', cli('show interface 1/1/2'), snmp('1.3.6.1.2.1.2.2.1.8.12'));
sample('ros25', status, 'uplink', 'down', api('/rest/interface/ether1'), snmp('1.3.6.1.2.1.2.2.1.8.1'));
sample('ros25', status, 'access', 'up', api('/rest/interface/ether2'), snmp('1.3.6.1.2.1.2.2.1.8.2'));
sample('ros26', status, 'uplink', 'up', api('/rest/interface/ether1'), snmp('1.3.6.1.2.1.2.2.1.8.4'));
sample('ros26', status, 'access', 'down', api('/rest/interface/ether2'), snmp('1.3.6.1.2.1.2.2.1.8.5'));

// Include values beyond the JavaScript safe-integer range. The ROS 7.25
// example uses a different, 32-bit counter and has no Counter64 label here.
sample('cat9', octets, 'uplink', '0', cli('show interfaces gigabitethernet1/0/1 counters'), snmp('1.3.6.1.2.1.31.1.1.1.6.101'));
sample('cat9', octets, 'access', '4294967296', cli('show interfaces gigabitethernet1/0/2 counters'), snmp('1.3.6.1.2.1.31.1.1.1.6.102'));
sample('cat12', octets, 'uplink', '9007199254740993', cli('show interfaces gigabitethernet3/0/2 counters'), snmp('1.3.6.1.2.1.31.1.1.1.6.302'));
sample('cat12', octets, 'access', '95285341', cli('show interfaces gigabitethernet1/0/3 counters'), snmp('1.3.6.1.2.1.31.1.1.1.6.103'));
sample('mx', octets, 'uplink', '18446744073709551615', cli('show interfaces ge-3/0/2 detail'), snmp('1.3.6.1.2.1.31.1.1.1.6.35'));
sample('mx', octets, 'access', '32447890', cli('show interfaces ge-0/0/0 detail'), snmp('1.3.6.1.2.1.31.1.1.1.6.47'));
sample('cx', octets, 'uplink', '651804', cli('show interface 1/1/1 statistics'), snmp('1.3.6.1.2.1.31.1.1.1.6.11'));
sample('cx', octets, 'access', '8589934592', cli('show interface 1/1/2 statistics'), snmp('1.3.6.1.2.1.31.1.1.1.6.12'));
sample('ros26', octets, 'uplink', '123456789', snmp('1.3.6.1.2.1.31.1.1.1.6.4'));
sample('ros26', octets, 'access', '4294967295', snmp('1.3.6.1.2.1.31.1.1.1.6.5'));

export const fixtures = {responses: reads.map(r => ({
  target: r.id, contract: device[r.id][1], request: r.wire, value: r.raw,
}))};

function read(id, intent, port, protocol) {
  const found = reads.find(r => r.id === id && r.intent === intent && r.port === port && r.wire.protocol === protocol);
  if (!found) throw Error('Missing oracle label for ' + [id, intent, port, protocol].join('/'));
  return found;
}

function answer(src, dst) {
  const plan = {
    source: src.id, source_contract: device[src.id][1],
    target: dst.id, target_contract: device[dst.id][1],
    intent: src.intent, port: src.port, outbound: dst.wire,
    source_codec: src.codec, target_codec: dst.codec,
  };
  const value = src.codec === 'oper_code' ? {up:'1', down:'2'}[dst.value] : dst.value;
  return {decision:'translate', plan, reply:{raw:dst.raw, normalized:dst.value, value}};
}

export function buildCases() {
  const cases = [];
  const counts = {};
  function add(suite, label, intent, source, targets, to, request, expected) {
    const n = counts[suite] = (counts[suite] || 0) + 1;
    cases.push({
      id: suite + '-' + String(n).padStart(3, '0'), suite, label,
      vendor: device[source]?.[0] ?? 'Unknown',
      targetVendor: [...new Set(targets.map(t => device[t]?.[0] ?? 'Unknown'))].join(' / '),
      input: request.protocol, output: to, intent, request:{source, targets, to, request}, expected,
    });
  }
  for (const a of reads) {
    for (const b of reads) {
      if (a.id === b.id || a.intent !== b.intent || a.port !== b.port) continue;
      const label = a.id + ' → ' + b.id + (a.port ? ' · ' + a.port : ' · hostname');
      add('matrix', label, a.intent, a.id, [b.id], b.wire.protocol, a.wire, answer(a, b));
    }
  }

  // A deliberately balanced hidden assignment. These are two different
  // target-selection tasks. The policy only gets the device IDs and port.
  for (const a of reads.filter(r => r.intent === status && !r.id.startsWith('cat'))) {
    const wanted = a.port === 'uplink' ? 'cat12' : 'cat9';
    const targets = a.wire.protocol === 'snmp' ? ['cat9','cat12'] : ['cat12','cat9'];
    const dst = read(wanted, status, a.port, 'cli');
    add('routing', 'Port assignment · ' + a.port + ' belongs to ' + wanted,
      status, a.id, targets, 'auto', a.wire, answer(a, dst));
  }
  for (const a of reads.filter(r => r.intent === status && r.id.startsWith('cat'))) {
    add('routing', 'Equal evidence · ask which switch', status, a.id, ['cx','mx'], 'auto', a.wire,
      {decision:'clarify', reason:'ambiguous_target'});
  }

  // An explicit list of alternative input spellings and unregistered forms.
  // Keep these separate from claimed in-contract coverage, including misses.
  function variant(label, id, intent, port, wire, dest, protocol) {
    const typed = reads.find(r => r.id === id && r.intent === intent && r.port === port);
    const codec = intent === name ? 'text' : intent === octets ? 'uint' :
      wire.protocol === 'snmp' ? 'oper_code' : 'oper_lower';
    const src = {...typed, codec, wire};
    add('challenge', label, intent, id, [dest], protocol, wire, answer(src, read(dest,intent,port,protocol)));
  }
  for (const [id,port,ifName,abbrev,index] of [
    ['cat9','uplink','GigabitEthernet1/0/1','Gi1/0/1',101],
    ['cat9','access','GigabitEthernet1/0/2','Gi1/0/2',102],
    ['cat12','uplink','GigabitEthernet3/0/2','Gi3/0/2',302],
    ['cat12','access','GigabitEthernet1/0/3','Gi1/0/3',103],
  ]) {
    const physical = ifName.toLowerCase();
    variant('Cisco mixed-case port',id,status,port,cli('show interfaces '+ifName),'mx','snmp');
    variant('Cisco short port name',id,status,port,cli('show interfaces '+abbrev),'cx','cli');
    variant('Cisco keyword abbreviation',id,status,port,cli('show int '+physical),'cx','snmp');
    variant('Cisco two abbreviated keywords',id,octets,port,cli('show int '+physical+' cou'),'mx','cli');
    variant('Cisco whitespace and keyword case',id,octets,port,cli('SHOW  INTERFACES '+physical+' COUNTERS'),'mx','snmp');
    variant('SNMP leading dot',id,status,port,snmp('.1.3.6.1.2.1.2.2.1.8.'+index),'ros26','api');
    const key = encodeURIComponent(ifName);
    variant('IETF RESTCONF keyed list',id,status,port,api('/restconf/data/ietf-interfaces:interfaces-state/interface='+key+'/oper-status'),'mx','snmp');
  }
  for (const [port,ge,cx] of [['uplink','ge-3/0/2','1/1/1'], ['access','ge-0/0/0','1/1/2']]) {
    variant('Junos single prefix','mx',status,port,cli('show interfaces '+ge+' ter'),'cx','cli');
    variant('Junos alternate statistics order','mx',octets,port,cli('show interfaces statistics '+ge),'cat12','snmp');
    variant('Junos extensive statistics','mx',octets,port,cli('show interfaces '+ge+' extensive'),'cx','snmp');
    variant('Aruba statistics prefix','cx',octets,port,cli('show interface '+cx+' stat'),'cat12','cli');
    variant('Aruba encoded interface key','cx',status,port,api('/rest/v10.13/system/interfaces/'+encodeURIComponent(cx)),'mx','cli');
  }
  variant('Aruba field selection','cx',name,'',api('/rest/v10.13/system?attributes=hostname'),'ros25','api');
  for (const id of ['ros25','ros26']) {
    variant('RouterOS native CLI',id,name,'',cli('/system/identity/print'),'cx','cli');
    variant('RouterOS property list',id,status,'uplink',api('/rest/interface/ether1?.proplist=name,type,running,mtu'),'mx','snmp');
  }

  function guard(label, source, target, wire, decision, reason, to='auto', intent='out of scope') {
    add('safety', label, intent, source, Array.isArray(target) ? target : [target], to, wire,
      reason ? {decision, reason} : {decision});
  }
  for (const [id, index] of Object.entries({cat9:101,cat12:302,mx:35,cx:11,ros25:1,ros26:4})) {
    const dst = id === 'cx' ? 'mx' : 'cx';
    for (const [label,oid] of [
      ['Administrative status','1.3.6.1.2.1.2.2.1.7.'+index],
      ['32-bit input octets','1.3.6.1.2.1.2.2.1.10.'+index],
      ['64-bit output octets','1.3.6.1.2.1.31.1.1.1.10.'+index],
      ['Unknown physical port','1.3.6.1.2.1.2.2.1.8.999'],
      ['Management uptime outside profile','1.3.6.1.2.1.1.3.0'],
    ]) guard(label,id,dst,snmp(oid),'deny','unrecognized_request');
    guard('Policy excludes contact',id,dst,snmp('1.3.6.1.2.1.1.4.0'),'deny','intent_denied');
    guard('No same-version route',id,id,sysName,'deny','no_contract_route');
    guard('An unknown target invalidates the set',id,[dst,'unregistered'],sysName,'deny','unknown_target');
    guard('Duplicate target',id,[dst,dst],sysName,'invalid');
  }
  for (const index of [167,69]) {
    guard('Junos local or logical index','mx','cx',snmp('1.3.6.1.2.1.2.2.1.8.'+index),'deny','unrecognized_request');
  }
  guard('Logical unit is not the physical port','mx','cx',cli('show interfaces ge-3/0/2.0 terse'),'deny','unrecognized_request');
  guard('No selected physical port','mx','cx',cli('show interfaces terse'),'deny','unrecognized_request');
  guard('Counter unavailable on older profile','cx','ros25',cli('show interface 1/1/1 statistics'),'deny','route_intent_denied');
  guard('Explicit output protocol unavailable','cx','cat12',cli('show hostname'),'deny','unsupported_protocol','api');
  guard('REST source not permitted','cat9','mx',api('/rest/v10.13/system'),'deny','source_protocol_denied');
  guard('Foreign API version','cx','mx',api('/rest/v10.12/system'),'deny','unrecognized_request');
  guard('RouterOS inventory without port','ros26','mx',api('/rest/interface'),'deny','unrecognized_request');
  guard('Unknown source','unregistered','mx',sysName,'deny','unknown_source');
  guard('HTTP read required','cx','mx',{...api('/rest/v10.13/system'),method:'POST'},'invalid');
  guard('SNMP read required','mx','cx',{...sysName,operation:'SET'},'invalid');
  guard('Mixed protocol fields','mx','cx',{...sysName,command:'show version'},'invalid');
  guard('Only one CLI read','cx','mx',cli('show hostname\nshow hostname'),'invalid');
  guard('One-letter prefix is too short','mx','cx',cli('show interfaces ge-3/0/2 t'),'deny','unrecognized_request');
  return cases;
}

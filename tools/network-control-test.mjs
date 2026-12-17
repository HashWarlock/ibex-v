// Exercises writes only against a fresh local copy. This process has no live adapter.
import {strict as assert} from 'node:assert';
import {spawnSync} from 'node:child_process';
import {openSync,closeSync,mkdtempSync,readFileSync,writeFileSync,copyFileSync,rmSync} from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';

const root = fileURLToPath(new URL('..',import.meta.url));
const dir = join(root,'examples/network/vendors');
const bin = join(root,'bin/ibex-net');
const args = ['--registry',join(dir,'registry.json'),'--memory',join(dir,'memory.json')];
const temp = mkdtempSync(join(root,'bin/control-test-'));
const state = join(temp,'state.json');
const input = join(temp,'request');
const output = join(temp,'response');
const text = path => readFileSync(path,'utf8');
const first = JSON.parse(text(join(dir,'change.json')));
let blocked = 0;
function run(op, req, flags=[], success=true) {
  const original = text(state);
  writeFileSync(input,typeof req==='string' ? req : JSON.stringify(req));
  const fds = [openSync(input,'r'),openSync(output,'w'),openSync(join(temp,'log'),'w')];
  let p;
  try {
    p = spawnSync(bin,[op,...args,...flags],{stdio:fds,timeout:8000});
  } finally { fds.forEach(fd=>closeSync(fd)); }
  if (p.error) throw p.error;
  if (op!=='apply' || !success) assert.equal(text(state),original,'Unexpected mutation');
  if (!success) {
    assert.equal(p.status,1);
    assert.equal(text(output),'');
    blocked++;
    return;
  }
  assert.equal(p.status,0,text(join(temp,'log')));
  return text(output).trim().split('\n').map(JSON.parse);
}
function apply(req,approval,ok) {
  return run('apply',req,['--state',state,'--approve',approval],ok);
}
try {
  copyFileSync(join(dir,'control-state.json'),state);
  const [plan] = run('plan',first);
  assert.equal(plan.outbound.oid,'1.3.6.1.2.1.31.1.1.1.18.302');
  assert.equal(plan.outbound.operation,'SET');
  const rpc = (id,method,params) => JSON.stringify({jsonrpc:'2.0',id,method,params});
  const mcp = run('mcp',[
    rpc(0,'initialize',{protocolVersion:'2025-11-25',capabilities:{},clientInfo:{name:'lab',version:'1'}}),
    JSON.stringify({jsonrpc:'2.0',method:'notifications/initialized'}),
    rpc(1,'tools/call',{name:'network_plan_change',arguments:first}),
    rpc(2,'tools/call',{name:'network_apply_change',arguments:first}),
  ].join('\n')+'\n');
  assert.deepEqual(mcp[1].result.structuredContent,plan);
  assert.equal(mcp[2].error.code,-32602);
  for (const delta of [{port:'access'},{contract:'c9300@17.9.1'},{protocol:'cli'},
    {approval:plan.approval},{command:'show hostname'},{target:'unregistered'},
    {intent:'unsupported'},{value:'two\nlines'},{value:first.expected}]) {
    run('plan',{...first,...delta},[],false);
  }
  run('apply',first,['--state',state],false);
  apply({...first,value:'Different description'},plan.approval,false);
  apply(JSON.stringify(first)+'\n'+JSON.stringify(first),plan.approval,false);
  const hostname = {intent:'system.name',target:'cat12',contract:first.contract,
    protocol:'snmp',expected:'dublin-lab',value:'campus-a',change_id:'LAB-002'};
  const changes = [first,hostname,
    {...hostname,protocol:'cli',expected:'campus-a',value:'campus-b',change_id:'LAB-003'},
    {...hostname,target:'ros26',contract:'hap-ax2@7.26',protocol:'api',
      expected:'Riga-Office-GW',value:'branch-b',change_id:'LAB-004'}];
  for (const change of changes) {
    const [p] = run('plan',change);
    const [receipt] = apply(change,p.approval,true);
    assert.deepEqual(receipt,{target:change.target,contract:change.contract,
      change_id:change.change_id,approval:p.approval,before:change.expected,after:change.value});
    const observed = JSON.parse(text(state));
    assert.equal(observed.values.find(v=>v.target===change.target && v.intent===change.intent &&
      v.port===(change.port??'')).value,change.value);
    apply(change,p.approval,false);
  }
  const stale = {...first,change_id:'LAB-STALE',value:'New proposal'};
  apply(stale,run('plan',stale)[0].approval,false);
  const reused = {...first,expected:first.value,value:first.expected};
  apply(reused,run('plan',reused)[0].approval,false);
  assert.deepEqual(JSON.parse(text(state)).used,changes.map(c=>c.change_id));
  console.log('Control verified · '+changes.length+' local writes and readbacks · '+blocked+
    ' blocked attempts with unchanged state · MCP preview only');
} finally {
  rmSync(temp,{recursive:true,force:true});
}

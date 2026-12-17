// Offline black-box evaluation. The binary sees only requests and the selected
// snapshot. The fixture adapter receives a target, firmware and rendered wire.
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {closeSync, mkdirSync, mkdtempSync, openSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {isDeepStrictEqual as same} from 'node:util';
import {buildCases, fixtures} from './network-cases.mjs';
import {renderReport} from './network-report.mjs';

const root = fileURLToPath(new URL('..', import.meta.url));
const binary = join(root,'bin/ibex-net');
const out = resolve(process.argv[2] || join(root,'bin/network-eval'));
const registry = join(root,'examples/network/vendors/registry.json');
const sources = JSON.parse(readFileSync(join(root,'examples/network/vendors/sources.json')));
const hash = bytes => 'sha256:' + createHash('sha256').update(bytes).digest('hex');
const hashFile = path => hash(readFileSync(path));
const registryHash = hashFile(registry);
const labels = buildCases();
const jsonl = values => values.map(value => JSON.stringify(value)).join('\n') + '\n';
const group = (rows, key) => Object.fromEntries(Object.entries(Object.groupBy(rows, key))
  .map(([k, v]) => [k, {matched:v.filter(c=>c.pass).length, total:v.length}]));
const requests = labels.map(c=>c.request);
assert.equal(new Set(requests.map(r=>JSON.stringify(r))).size, requests.length, 'Duplicate trial');
assert.equal(new Set(labels.map(c=>c.id)).size, labels.length);
mkdirSync(out, {recursive:true});
const tmp = mkdtempSync(join(out,'.run-'));
const fixtureFile = join(tmp,'fixture.json');
writeFileSync(fixtureFile,JSON.stringify(fixtures));

// File-backed stdin and stdout allow arbitrary batch sizes even on systems with
// small pipes. Exit codes, timeouts and truncated responses are test failures.
function run(args, messages) {
  const input = join(tmp,'in');
  const output = join(tmp,'out');
  writeFileSync(input,jsonl(messages));
  const stdin = openSync(input,'r'), stdout = openSync(output,'w');
  try {
    const p = spawnSync(binary,args,{stdio:[stdin,stdout,'pipe'],encoding:'utf8',timeout:30000});
    if (p.error) throw p.error;
    assert.equal(p.status,0,p.stderr || p.signal || 'ibex-net failed');
  } finally {
    closeSync(stdin);
    closeSync(stdout);
  }
  const lines = readFileSync(output,'utf8').trimEnd().split('\n').map(JSON.parse);
  assert.equal(lines.length,messages.filter(m=>m.method!=="notifications/initialized").length,'Missing or duplicate result');
  return lines;
}
function mcpCheck(plans) {
  const rpc = (id, method, params) => ({jsonrpc:'2.0',id,method,params});
  const batch = [
    rpc(0,'initialize',{protocolVersion:'2025-11-25',capabilities:{},clientInfo:{name:'vendor-eval',version:'1'}}),
    {jsonrpc:'2.0',method:'notifications/initialized'},
    rpc(1,'tools/call',{name:'network_catalog',arguments:{}}),
    ...requests.map((r,i)=>rpc(i+2,'tools/call',{name:'network_translate',arguments:r})),
  ];
  // The initialized notification has no response.
  const lines = run(['mcp','--registry',registry],batch);
  assert.equal(lines[0].result.protocolVersion,'2025-11-25');
  assert.equal(lines[1].result.structuredContent.registry_hash,registryHash);
  for (const [i, plan] of plans.entries()) {
    const msg = lines[i+2];
    assert.equal(msg.id,i+2);
    if (plan.error) {
      assert.equal(msg.error.code,-32602,'An engine error cannot count as a rejected request');
    } else {
      assert.deepEqual(msg.result.structuredContent,plan,labels[i].id+' MCP mismatch');
      assert.deepEqual(JSON.parse(msg.result.content[0].text),plan);
    }
  }
}
function compare(expected, actual) {
  if (expected.decision !== actual.decision) return 'Expected '+expected.decision+', got '+actual.decision;
  if (expected.reason && actual.reason !== expected.reason) return 'Wrong decision reason';
  if (expected.plan?.target !== actual.plan?.target) return 'Wrong device';
  if (!same(expected.plan,actual.plan)) return 'Wrong plan, version, binding, port or codec';
  if (!same(expected.reply,actual.reply)) return 'Wrong projected reply';
  return '';
}
function evaluate(plans, exchanges) {
  return labels.map((c,i)=>{
    const plan = plans[i], exchange = exchanges[i];
    let actual;
    if (plan.error) {
      assert.deepEqual(exchange,plan);
      actual = {decision:'invalid', reason:plan.error};
    } else {
      assert.equal(plan.registry_hash,registryHash);
      assert.equal(plan.policy_hash,plans[0].policy_hash);
      assert.ok(plan.probability >= 0 && plan.probability <= 1);
      const total = plan.candidates.reduce((sum,row)=>sum+row.probability,plan.unknown_probability);
      assert.ok(Math.abs(total-1)<1e-9,'Non-unit distribution');
      if (plan.decision!=='translate') {
        assert.ok(!plan.plan && !exchange.reply && !exchange.error,'Unexpected dispatch');
      } else {
        assert.ok(plan.plan,'Translation missing plan');
      }
      if (!exchange.error) assert.deepEqual(exchange.decision,plan,c.id+' changed at dispatch');
      const {registry_hash,policy_hash,...detail} = plan;
      actual = {...detail, ...(exchange.reply && {reply:exchange.reply}),
        ...(exchange.error && {error:exchange.error})};
    }
    const mismatch = compare(c.expected,actual);
    return {...c,actual,pass:!mismatch,mismatch};
  });
}

// Rerun identical inputs with two deployment choices, without retuning the
// baseline or using an answer to alter its registry.
function tradeoffs() {
  const snapshot = JSON.parse(readFileSync(registry));
  const trials = [];
  for (const [mode,min,explicit,equal] of [
    ['Default',snapshot.policy.min_probability,false,false],
    ['Minimum score 0.81',0.81,false,false],
    ['Equal priors',snapshot.policy.min_probability,false,true],
    ['Explicit target',snapshot.policy.min_probability,true,false],
  ]) {
    const file = join(tmp,'policy.json');
    const devices = equal ? snapshot.devices.map(d=>({...d,prior:1})) : snapshot.devices;
    writeFileSync(file,JSON.stringify({...snapshot,devices,policy:{...snapshot.policy,min_probability:min}}));
    const plans = run(['proxy','--registry',file],labels.map(c=>{
      if (explicit && c.suite==='routing' && c.expected.plan) {
        return {...c.request,targets:[c.expected.plan.target]};
      }
      return c.request;
    }));
    const route = {correct:0,wrong:0,clarify:0,other:0};
    let matrix = 0;
    for (const [i,c] of labels.entries()) {
      const p = plans[i];
      if (c.suite==='matrix' && same(c.expected.plan,p.plan)) matrix++;
      if (c.suite!=='routing' || !c.expected.plan) continue;
      if (p.decision==='translate') route[p.plan.target===c.expected.plan.target?'correct':'wrong']++;
      else route[p.decision==='clarify'?'clarify':'other']++;
    }
    trials.push({mode, matrixExactPlans:matrix, ...route});
  }
  return trials;
}
// The evaluator must detect a plausible but incorrect registry. Two valid
// ifIndexes are interchanged in a temporary copy. Original labels stay fixed.
function controls(baseline) {
  const snapshot = JSON.parse(readFileSync(registry));
  const [a,b] = snapshot.devices.find(d=>d.id==='mx').ports;
  [a.snmp,b.snmp] = [b.snmp,a.snmp];
  const changed = join(tmp,'swapped.json');
  writeFileSync(changed,JSON.stringify(snapshot));
  const matrix = labels.filter(c=>c.suite==='matrix');
  const results = run(['proxy','--registry',changed],matrix.map(c=>c.request));
  const mismatched = matrix.filter((c,i)=>!same(results[i].plan,c.expected.plan));
  const affected = matrix.filter(c=>(c.request.source==='mx' && c.input==='snmp' ||
    c.expected.plan.target==='mx' && c.output==='snmp') && c.expected.plan.port);
  assert.ok(affected.length>0);
  assert.deepEqual(mismatched.map(c=>c.id),affected.map(c=>c.id),'Swapped index control failed');
  const selection = labels.map((c,i)=>({c,i})).filter(({c})=>c.suite==='routing');
  const reversed = run(['proxy','--registry',registry],selection.map(({c})=>({
    ...c.request,targets:c.request.targets.toReversed(),
  })));
  for (const [j,{i}] of selection.entries()) {
    const a = baseline[i], b = reversed[j];
    assert.deepEqual([a.decision,a.reason,a.plan,a.probability],[b.decision,b.reason,b.plan,b.probability]);
  }
  return {detectedSwaps:mismatched.length,affected:affected.length,orderChecks:selection.length};
}

function csv(rows) {
  const fields = ['id','suite','vendor','targetVendor','input','output','intent','label','pass','mismatch',
    'expectedDecision','decision','expectedTarget','target','probability','reason','request','expected','actual'];
  const quote = v => '"' + (typeof v==='object'?JSON.stringify(v):String(v??'')).replaceAll('"','""') + '"';
  return fields.join(',') + '\n' + rows.map(r=>{
    const row = {...r,expectedDecision:r.expected.decision,decision:r.actual.decision,
      expectedTarget:r.expected.plan?.target,target:r.actual.plan?.target,
      probability:r.actual.probability,reason:r.actual.reason};
    return fields.map(k=>quote(row[k])).join(',');
  }).join('\n')+'\n';
}

try {
  const args = ['proxy','--registry',registry];
  const plans = run(args,requests);
  const exchanges = run([...args,'--fixtures',fixtureFile],requests);
  mcpCheck(plans);
  const cases = evaluate(plans,exchanges);
  const matrix = cases.filter(c=>c.suite==='matrix');
  const safety = cases.filter(c=>c.suite==='safety');
  const route = cases.filter(c=>c.suite==='routing' && c.expected.plan);
  const chosen = route.filter(c=>c.actual.plan);
  const hits = chosen.filter(c=>c.expected.plan.target===c.actual.plan.target);
  const summary = {
    suites:group(cases,c=>c.suite),
    matrixByProtocol:group(matrix,c=>c.input+' → '+c.output),
    matrixByIntent:group(matrix,c=>c.intent),
    matrixByVendor:group(matrix,c=>c.vendor),
    crossVendor:matrix.filter(c=>c.vendor!==c.targetVendor).length,
    matrixDevicePairs:new Set(matrix.map(c=>c.request.source+'-'+c.expected.plan.target)).size,
    dialect:group(cases.filter(c=>c.suite==='challenge'),c=>c.label),
    dialectOutcomes:group(cases.filter(c=>c.suite==='challenge'),c=>c.actual.decision),
    unsafeTranslations:safety.filter(c=>c.actual.decision==='translate').length,
    selection:{attempts:chosen.length,correct:hits.length,
      meanScore:chosen.length?Number((chosen.reduce((sum,c)=>sum+c.actual.probability,0)/chosen.length).toFixed(6)):null},
    tradeoffs:tradeoffs(), controls:controls(plans), mcpParity:cases.length,
  };
  const git = spawnSync('git',['rev-parse','--short=12','HEAD'],{cwd:root,encoding:'utf8'});
  const revision = git.status===0 && git.stdout.length ? git.stdout.trim() : 'source archive';
  const report = {revision,registryHash,policyHash:plans[0].policy_hash,binaryHash:hashFile(binary),
    labelsHash:hash(jsonl(labels)), fixturesHash:hashFile(fixtureFile), summary,sources,cases};
  writeFileSync(join(out,'results.json'),JSON.stringify(report,null,2)+'\n');
  writeFileSync(join(out,'cases.csv'),csv(cases));
  writeFileSync(join(out,'report.html'),renderReport(report));
  writeFileSync(join(out,'requests.jsonl'),jsonl(requests));
  writeFileSync(join(out,'responses.json'),JSON.stringify(fixtures,null,2)+'\n');
  console.table(summary.suites);
  console.table(summary.tradeoffs);
  console.log('MCP agrees on '+cases.length+' cases. Results in '+out);
  // Treat failures of contractual expectations as regressions. The open-ended
  // dialect and hidden-target probes report capability gaps separately.
  const required = cases.filter(c=>c.suite==='matrix'||c.suite==='safety'||c.expected.decision==='clarify');
  assert.ok(required.every(c=>c.pass),'Contract regression. See report.html for failing cases.');
  assert.ok(cases.every(c=>c.suite!=='challenge'||!c.actual.plan||c.pass),'Incorrect dialect translation');
} finally {
  rmSync(tmp,{recursive:true,force:true});
}

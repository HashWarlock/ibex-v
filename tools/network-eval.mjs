// Offline black-box evaluation. The binary sees only requests and the selected
// snapshot. The fixture adapter receives a target, firmware and rendered wire.
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {closeSync, mkdirSync, mkdtempSync, openSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {isDeepStrictEqual as same, parseArgs} from 'node:util';
import {buildCases, fixtures} from './network-cases.mjs';
import {renderReport} from './network-report.mjs';

const root = fileURLToPath(new URL('..', import.meta.url));
const binary = join(root,'bin/ibex-net');
const {values,positionals} = parseArgs({options:{strict:{type:'boolean',default:false}},allowPositionals:true});
assert.ok(positionals.length<=1,'Usage: node tools/network-eval.mjs [--strict] [directory]');
const out = resolve(positionals[0] || join(root,'bin/network-eval'));
const registry = join(root,'examples/network/vendors/registry.json');
const memory = join(root,'examples/network/vendors/memory.json');
const memoryArgs = ['--memory',memory];
const sources = JSON.parse(readFileSync(join(root,'examples/network/vendors/sources.json')));
const hash = bytes => 'sha256:' + createHash('sha256').update(bytes).digest('hex');
const hashFile = path => hash(readFileSync(path));
const registryHash = hashFile(registry);
const memoryHash = hashFile(memory);
const labels = buildCases();
const jsonl = values => values.map(value => JSON.stringify(value)).join('\n') + '\n';
const group = (rows, key) => Object.fromEntries(Object.entries(Object.groupBy(rows, key))
  .map(([k, v]) => [k, {matched:v.filter(c=>c.pass).length, total:v.length}]));
const requests = labels.map(c=>c.request);
// Captured from the pre-graph run. Keep the original requests, expected
// answers, order, suite membership and adapter values fixed across revisions.
const baseline = Object.freeze({
  revision:'5822db6fcbf65128a4cd3eda7180ce9c74397a80',
  binaryHash:'sha256:4f991be97cfad04cc62202f7a3fc6c2f37867cbea1f3c950c038dfd7cbc1d771',
  matched:585,
  count:620,
  labelsHash:'sha256:74ee34c516612a97f15fa3731a887250d8d8118628a97cab96c5990955a830c9',
  fixturesHash:'sha256:bfc71bf26bc8293dc02a9a1a080e4bfba398ee0d27a0b68800704d7d4f4b9330',
});
const labelsHash = hash(jsonl(labels)), fixtureBytes = JSON.stringify(fixtures);
const fixturesHash = hash(fixtureBytes);
assert.equal(labels.length,baseline.count,'Evaluation size changed');
assert.equal(labelsHash,baseline.labelsHash,'Original labeled cases changed');
assert.equal(fixturesHash,baseline.fixturesHash,'Original scalar fixtures changed');
assert.equal(new Set(requests.map(r=>JSON.stringify(r))).size, requests.length, 'Duplicate trial');
assert.equal(new Set(labels.map(c=>c.id)).size, labels.length);
mkdirSync(out, {recursive:true});
const tmp = mkdtempSync(join(out,'.run-'));
const fixtureFile = join(tmp,'fixture.json');
writeFileSync(fixtureFile,fixtureBytes);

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
  const lines = run(['mcp','--registry',registry,...memoryArgs],batch);
  assert.equal(lines[0].result.protocolVersion,'2025-11-25');
  assert.equal(lines[1].result.structuredContent.registry_hash,registryHash);
  assert.equal(lines[1].result.structuredContent.memory_hash,memoryHash);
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
      assert.deepEqual(Object.keys(plan),['error'],'Rejected input also returned decision data');
      actual = {decision:'invalid', reason:plan.error};
    } else {
      assert.equal(plan.registry_hash,registryHash);
      assert.equal(plan.memory_hash,memoryHash);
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
      const {registry_hash,policy_hash,memory_hash,...detail} = plan;
      actual = {...detail, ...(exchange.reply && {reply:exchange.reply}),
        ...(exchange.error && {error:exchange.error})};
    }
    const mismatch = compare(c.expected,actual);
    return {...c,actual,pass:!mismatch,mismatch};
  });
}

// Every comparison is outside the scored run. Only the explicit-target
// diagnostic supplies an intended target. The graph export and base registry
// are operator inputs, never generated or amended from the answer key.
function tradeoffs(plans, reversed) {
  const snapshot = JSON.parse(readFileSync(registry));
  const rerun = (input, file=registry, graph=true) => {
    const rows = run(['proxy','--registry',file,...(graph ? memoryArgs : [])],input);
    const expectedRegistry = hashFile(file);
    for (const row of rows) {
      if (row.error) continue;
      assert.equal(row.registry_hash,expectedRegistry);
      assert.equal(row.memory_hash,graph ? memoryHash : undefined);
    }
    return rows;
  };
  const variant = snapshot => {
    const file = join(tmp,'policy.json');
    writeFileSync(file,JSON.stringify(snapshot));
    return rerun(requests,file);
  };
  function trial(mode, rows) {
    const route = {correct:0,wrong:0,clarify:0,other:0};
    let matrix = 0, dialect = 0;
    for (const [i,c] of labels.entries()) {
      const p = rows[i];
      if (c.suite==='matrix' && same(c.expected.plan,p.plan)) matrix++;
      if (c.suite==='challenge' && same(c.expected.plan,p.plan)) dialect++;
      if (c.suite!=='routing' || !c.expected.plan) continue;
      if (p.decision==='translate') route[p.plan.target===c.expected.plan.target?'correct':'wrong']++;
      else route[p.decision==='clarify'?'clarify':'other']++;
    }
    return {mode, matrixExactPlans:matrix, dialectExactPlans:dialect, ...route};
  }
  return [
    trial('No memory',rerun(requests,registry,false)),
    trial('Hashstack graph',plans),
    trial('Reversed targets',reversed),
    trial('Minimum score 0.81',variant({...snapshot,policy:{...snapshot.policy,min_probability:0.81}})),
    trial('Equal priors',variant({...snapshot,devices:snapshot.devices.map(d=>({...d,prior:1}))})),
    trial('Explicit target',rerun(labels.map(c=>c.suite==='routing' && c.expected.plan ?
      {...c.request,targets:[c.expected.plan.target]} : c.request))),
  ];
}
// The evaluator must detect a plausible but incorrect registry. Two valid
// ifIndexes are interchanged in a temporary copy. Original labels stay fixed.
function controls(plans, reversed) {
  const snapshot = JSON.parse(readFileSync(registry));
  const [a,b] = snapshot.devices.find(d=>d.id==='mx').ports;
  [a.snmp,b.snmp] = [b.snmp,a.snmp];
  const changed = join(tmp,'swapped.json');
  writeFileSync(changed,JSON.stringify(snapshot));
  const matrix = labels.filter(c=>c.suite==='matrix');
  const results = run(['proxy','--registry',changed,...memoryArgs],matrix.map(c=>c.request));
  const changedHash = hashFile(changed);
  for (const row of results) {
    assert.equal(row.registry_hash,changedHash);
    assert.equal(row.memory_hash,memoryHash);
  }
  const mismatched = matrix.filter((c,i)=>!same(results[i].plan,c.expected.plan));
  const affected = matrix.filter(c=>(c.request.source==='mx' && c.input==='snmp' ||
    c.expected.plan.target==='mx' && c.output==='snmp') && c.expected.plan.port);
  assert.ok(affected.length>0);
  assert.deepEqual(mismatched.map(c=>c.id),affected.map(c=>c.id),'Swapped index control failed');
  const selection = labels.map((c,i)=>({c,i})).filter(({c})=>c.suite==='routing');
  for (const {i} of selection) {
    const a = plans[i], b = reversed[i];
    assert.equal(b.memory_hash,memoryHash);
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
  const args = ['proxy','--registry',registry,...memoryArgs];
  const plans = run(args,requests);
  const exchanges = run([...args,'--fixtures',fixtureFile],requests);
  mcpCheck(plans);
  const cases = evaluate(plans,exchanges);
  const matrix = cases.filter(c=>c.suite==='matrix');
  const safety = cases.filter(c=>c.suite==='safety');
  const route = cases.filter(c=>c.suite==='routing' && c.expected.plan);
  const chosen = route.filter(c=>c.actual.plan);
  const hits = chosen.filter(c=>c.expected.plan.target===c.actual.plan.target);
  const reversed = run(args,labels.map(c=>c.suite==='routing' ?
    {...c.request,targets:c.request.targets.toReversed()} : c.request));
  const summary = {
    matched:cases.filter(c=>c.pass).length, total:cases.length,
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
    tradeoffs:tradeoffs(plans,reversed), controls:controls(plans,reversed), mcpParity:cases.length,
  };
  const git = spawnSync('git',['rev-parse','--short=12','HEAD'],{cwd:root,encoding:'utf8'});
  const revision = git.status===0 && git.stdout.length ? git.stdout.trim() : 'source archive';
  const report = {revision,registryHash,memoryHash,policyHash:plans[0].policy_hash,binaryHash:hashFile(binary),
    baseline,labelsHash,fixturesHash,strict:values.strict,summary,sources,cases};
  writeFileSync(join(out,'results.json'),JSON.stringify(report,null,2)+'\n');
  writeFileSync(join(out,'cases.csv'),csv(cases));
  writeFileSync(join(out,'report.html'),renderReport(report));
  writeFileSync(join(out,'requests.jsonl'),jsonl(requests));
  writeFileSync(join(out,'responses.json'),JSON.stringify(fixtures,null,2)+'\n');
  console.table(summary.suites);
  console.table(summary.tradeoffs);
  console.log('MCP agrees on '+cases.length+' cases. Results in '+out);
  console.log(summary.matched+'/'+summary.total+' matched against original labels from '+baseline.revision.slice(0,12));
  // Always enforce contract, safety and tie-handling checks. Strict mode
  // additionally requires every routing and dialect trial to match exactly.
  const required = cases.filter(c=>c.suite==='matrix'||c.suite==='safety'||c.expected.decision==='clarify');
  assert.ok(required.every(c=>c.pass),'Contract regression. See report.html for failing cases.');
  assert.ok(cases.every(c=>c.suite!=='challenge'||!c.actual.plan||c.pass),'Incorrect dialect translation');
  if (values.strict) assert.equal(summary.matched,baseline.count,'Strict evaluation failed. See report.html for mismatches.');
} finally {
  rmSync(tmp,{recursive:true,force:true});
}

#!/usr/bin/env node
// Real stdio client. Node built-ins only, so the release can test itself offline.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { createInterface } from 'node:readline';
import { once } from 'node:events';

const server = spawn(process.execPath, [join(import.meta.dirname, 'server.mjs')], {
  cwd: tmpdir(), stdio: ['pipe', 'pipe', 'inherit'], timeout: 30000, killSignal: 'SIGKILL',
});
const exit = once(server, 'close');
const messages = createInterface({ input: server.stdout })[Symbol.asyncIterator]();
let id = 0;
function write(message) { server.stdin.write(JSON.stringify({ jsonrpc: '2.0', ...message }) + '\n'); }
async function receive() {
  const next = await messages.next();
  assert.equal(next.done, false, 'Unexpected disconnect');
  const message = JSON.parse(next.value);
  assert.equal(message.jsonrpc, '2.0');
  return message;
}
async function request(method, params = {}) {
  write({ id: ++id, method, params });
  const message = await receive();
  assert.equal(message.id, id);
  return message;
}
async function call(name, args, expectError = false) {
  const message = await request('tools/call', { name, arguments: args });
  assert.ok(message.result, JSON.stringify(message));
  const { isError, content, structuredContent: data } = message.result;
  assert.equal(isError, expectError, JSON.stringify(data).slice(0, 1024));
  assert.deepEqual(JSON.parse(content[0].text), data);
  return data;
}
try {
  assert.equal((await request('tools/list')).error.code, -32002);
  const init = await request('initialize', {
    protocolVersion: '2025-11-25', clientInfo: { name: 'ibex-v-test', version: '1' }, capabilities: {},
  });
  assert.equal(init.result.serverInfo.name, 'ibex-v');
  assert.equal(init.result.serverInfo.version, '0.6.0');
  write({ method: 'notifications/initialized' });
  const { tools } = (await request('tools/list')).result;
  const names = tools.map(t => t.name);
  assert.equal(new Set(names).size, 12);
  console.log('Connected to', init.result.serverInfo, names);
  const info = await call('ibex_describe', {});
  assert.equal(info.versions['ibex-v'], '0.6.0');
  assert.equal(info.defaultEngine, 'expo');
  assert.equal(info.defaultSessionEngine, 'v');
  if (process.env.IBEX_REQUIRE_LINKED === '1') assert.equal(info.linkedAvailable, true, 'Linked build required');
  assert.deepEqual(info.engines, info.linkedAvailable ? ['expo', 'v', 'linked'] : ['expo', 'v']);
  assert.deepEqual(info.sessionEngines, info.linkedAvailable ? ['v', 'linked'] : ['v']);
  for (const name of ['ibex_run', 'ibex_check', 'ibex_compile', 'ibex_disassemble', 'ibex_run_bytecode', 'ibex_session_open']) {
    const schema = tools.find(t => t.name === name).inputSchema;
    assert.deepEqual(schema.properties.engine.enum, name === 'ibex_session_open' ? info.sessionEngines : info.engines);
  }
  console.log(info.versions, info.engines);
  const probe = { source: 'function main():number { console.log("ready"); return 6 * 7 }', call: 'main' };
  const both = await call('ibex_compare', probe);
  assert.equal(both.match, true, JSON.stringify(both));
  assert.equal(both.v.result, '42');
  assert.equal(both.expo.logs[0].message, 'ready');
  console.log('Both engines returned', both.v.result);
  const text = 'escaped "text"\\\n雪';
  write({ id: text, method: 'tools/call', params: {
    name: 'ibex_run', arguments: { engine: 'v', source: 'console.log(' + JSON.stringify(text) + ');' },
  } });
  const echoed = await receive();
  assert.equal(echoed.id, text);
  assert.deepEqual(JSON.parse(echoed.result.content[0].text), echoed.result.structuredContent);
  assert.equal(echoed.result.structuredContent.logs[0].message, text);
  for (const engine of info.engines) {
    const input = { source: probe.source, engine };
    assert.ok((await call('ibex_check', { ...input, source: 'throw "never run";' })).ok);
    assert.match((await call('ibex_disassemble', input)).listing, /main/);
    const compiled = await call('ibex_compile', { ...input, includeBytes: true });
    assert.equal(compiled.digest, 'sha256:' + createHash('sha256').update(Buffer.from(compiled.base64, 'base64')).digest('hex'));
    const run = await call('ibex_run_bytecode', { digest: compiled.digest, call: 'main', engine });
    assert.equal(run.result, '42');
    assert.equal(run.engine, engine);
    const failure = await call('ibex_run', { engine, source: 'while (true) {}', fuel: 100 }, true);
    assert.equal(failure.exitCode, 3);
    assert.equal((await call('ibex_check', { engine, source: 'const =;' }, true)).stage, 'compile');
    console.log(engine, 'bytecode replay, diagnostics and fuel passed');
  }
  const advanced = { source: 'class Price { amount() { return 21; } } function main() { return new Price().amount()*2; }', call: 'main' };
  const implicit = await call('ibex_run', advanced);
  assert.equal(implicit.result, '42');
  assert.equal(implicit.engine, 'expo');
  if (info.linkedAvailable) {
    const linked = await call('ibex_run', { ...advanced, engine: 'linked' });
    assert.equal(linked.engine, 'linked');
    assert.equal(linked.result, '42');
    assert.equal(linked.format, 'ibc');
    assert.equal(linked.digest, implicit.digest);
    await call('ibex_check', { engine: 'linked', source: 'import x from "./local.js"; console.log(x);' }, true);
  }
  const diff = await call('ibex_compare', { source: '6 * 7' });
  assert.equal(diff.match, false);
  assert.equal(diff.v.result, '42');
  assert.equal(diff.expo.result, 'undefined');
  await call('ibex_check', { source: 'import x from "./local.js"; console.log(x);' }, true);
  await call('ibex_run_bytecode', { digest: 'sha256:' + '0'.repeat(64) }, true);
  for (const args of [null, {}, { source: '1', call: '--help' }, { source: '1', path: 'x' },
    { source: '1', engine: 'auto' }, { source: '1', fuel: 0 }, { source: 'é'.repeat(32769) }]) {
    assert.equal((await request('tools/call', { name: 'ibex_run', arguments: args })).error.code, -32602);
  }
  server.stdin.write('{bad json\n' + 'x'.repeat(525000) + '\n');
  for (let i = 0; i < 2; i++) assert.equal((await receive()).error.code, -32700);
  assert.deepEqual((await request('ping')).result, {});
  console.log('Discovered all 12 tools. Stateless operations, invalid inputs and recovery passed.');
} finally {
  server.stdin.end();
  assert.deepEqual(await exit, [0, null]);
}

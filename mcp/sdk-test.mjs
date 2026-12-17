// Optional independent interoperability test, see docs/mcp.md.
import assert from 'node:assert/strict';
import { join } from 'node:path';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StdioClientTransport } from '@modelcontextprotocol/sdk/client/stdio.js';

const client = new Client({ name: 'ibex-v-sdk-check', version: '0.6.0' });
const script = process.argv[2] || join(import.meta.dirname, 'server.mjs');
async function call(name, args = {}) {
  const result = await client.callTool({ name, arguments: args });
  assert.equal(result.isError, false, name + ': ' + result.content[0].text);
  assert.equal(result.structuredContent.ok, true);
  return result.structuredContent;
}

await client.connect(new StdioClientTransport({ command: process.execPath, args: [script] }));
try {
  const { tools } = await client.listTools();
  assert.equal(tools.length, 12);
  const args = { source: 'function test(): number { return 42; }', call: 'test' };
  const compiled = await call('ibex_compile', { source: args.source });
  const replay = await call('ibex_run_bytecode', { digest: compiled.digest, call: 'test' });
  assert.equal(replay.result, '42');
  assert.equal((await call('ibex_compare', args)).match, true);
  assert.equal((await call('ibex_run', { ...args, engine: 'v' })).result, '42');

  const { sessionEngines } = await call('ibex_describe');
  assert.ok(sessionEngines.includes('v'));
  if (process.env.IBEX_REQUIRE_LINKED === '1') assert.ok(sessionEngines.includes('linked'));
  for (const engine of sessionEngines) {
    const counter = { engine, source: 'let n = 0; function next() { n++; return n; }' };
    const checked = await call('ibex_check', counter);
    assert.equal(checked.cacheHit, false);
    const opened = await call('ibex_session_open', { engine, digest: checked.digest });
    assert.equal(opened.engine, engine);
    const { sessionId } = opened;
    const next = async () => (await call('ibex_session_call', { sessionId, call: 'next' })).result;
    try {
      assert.equal(await next(), '1');
      const fresh = await call('ibex_run', { ...counter, call: 'next' });
      assert.equal(fresh.cacheHit, true);
      assert.equal(fresh.result, '1');
      await call('ibex_cache_clear');
      assert.equal((await call('ibex_check', counter)).cacheHit, false);
      assert.equal(await next(), '2');
      await call('ibex_session_reset', { sessionId });
      assert.equal(await next(), '1');
    } finally { await call('ibex_session_close', { sessionId }); }
  }
  console.log('Official SDK verified 12 listed tools, IBC replay, cache reuse and sessions for', sessionEngines);
} finally { await client.close(); }

#!/usr/bin/env node
// Exercise session and cache boundaries over real MCP stdio connections.
import assert from 'node:assert/strict';
import { mkdtempSync, readdirSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { withServer } from './client.mjs';

const counter = {
  engine: 'v', language: 'js',
  source: `
    let count = 0;
    console.log("ready");
    function next() { count++; console.log(count); return count; }
    function sample() { return Math.random(); }
    function clock() { return Date.now(); }
    function fail() { throw "expected failure"; }
    function spin() { while (true) {} }
  `,
};

async function ok(client, name, args = {}) {
  const report = await client.call(name, args);
  assert.equal(report.ok, true, name + ': ' + JSON.stringify(report.error));
  return report;
}

async function failure(client, name, args, expected) {
  const report = await client.call(name, args);
  assert.equal(report.ok, false, name + ' unexpectedly succeeded');
  assert.match(report.error.message, expected);
  return report;
}

const call = (client, sessionId, call) => ok(client, 'ibex_session_call', { sessionId, call });

async function expired(client, digest) {
  await failure(client, 'ibex_run_bytecode', { digest }, /digest/i);
  await failure(client, 'ibex_session_open', { digest }, /digest/i);
}

test('V sessions retain globals and RNG, recover from errors and reset in place', () => withServer(async client => {
  const opened = await ok(client, 'ibex_session_open', { ...counter, seed: 7, nowMs: 1234, fuel: 1000 });
  const { sessionId } = opened;
  assert.match(sessionId, /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/);
  assert.deepEqual(opened.logs.map(e => e.message), ['ready']);
  const first = await call(client, sessionId, 'next');
  assert.equal(first.result, '1');
  assert.deepEqual(first.logs.map(e => e.message), ['1']);
  assert.equal((await call(client, sessionId, 'clock')).result, '1234');
  const sample = (await call(client, sessionId, 'sample')).result;
  assert.notEqual((await call(client, sessionId, 'sample')).result, sample);

  await failure(client, 'ibex_session_call', { sessionId, call: 'fail' }, /expected failure/);
  await failure(client, 'ibex_session_call', { sessionId, call: 'spin' }, /fuel/i);
  assert.equal((await call(client, sessionId, 'next')).result, '2');
  const reset = await ok(client, 'ibex_session_reset', { sessionId });
  assert.deepEqual(reset.logs, opened.logs);
  assert.equal((await call(client, sessionId, 'next')).result, '1');
  assert.equal((await call(client, sessionId, 'sample')).result, sample);
  await ok(client, 'ibex_session_close', { sessionId });
  await failure(client, 'ibex_session_call', { sessionId, call: 'next' }, /session/i);
  await failure(client, 'ibex_session_reset', { sessionId }, /session/i);
  await assert.rejects(client.call('ibex_session_close', { sessionId: '!!' }), /sessionId/i);
}));

test('handles and digests stay local, cache clearing preserves live sessions', () => withServer(async client => {
  const { digest } = await ok(client, 'ibex_compile', counter);
  const { sessionId: a } = await ok(client, 'ibex_session_open', { digest });
  const { sessionId: b } = await ok(client, 'ibex_session_open', counter);
  assert.notEqual(a, b);
  assert.equal((await call(client, a, 'next')).result, '1');
  assert.equal((await call(client, a, 'next')).result, '2');
  assert.equal((await call(client, b, 'next')).result, '1');

  await withServer(async other => {
    await failure(other, 'ibex_session_call', { sessionId: a, call: 'next' }, /session/i);
    await expired(other, digest);
    assert.equal((await ok(other, 'ibex_check', counter)).cacheHit, false);
    await ok(other, 'ibex_cache_clear');
  });
  assert.equal((await ok(client, 'ibex_check', counter)).cacheHit, true);
  await ok(client, 'ibex_cache_clear');
  await expired(client, digest);
  assert.equal((await call(client, a, 'next')).result, '3');
  await ok(client, 'ibex_session_close', { sessionId: a });
  assert.equal((await call(client, b, 'next')).result, '2');
  await ok(client, 'ibex_session_reset', { sessionId: b });
  assert.equal((await call(client, b, 'next')).result, '1');
  await ok(client, 'ibex_session_close', { sessionId: b });
  assert.equal((await ok(client, 'ibex_compile', counter)).cacheHit, false);
}));

test('check, compile and run share artifacts by engine, language and source with fresh state on every run', () =>
  withServer(async client => {
    const { engines } = await ok(client, 'ibex_describe');
    for (const engine of engines) {
      const input = { ...counter, engine };
      const checked = await ok(client, 'ibex_check', input);
      assert.equal(checked.cacheHit, false);
      const compiled = await ok(client, 'ibex_compile', { ...input, includeBytes: true });
      assert.equal(compiled.cacheHit, true);
      assert.equal(compiled.digest, checked.digest);
      assert.equal(Buffer.from(compiled.base64, 'base64').length, compiled.byteLength);
      for (const call of ['next', 'next', 'clock']) {
        const run = await ok(client, 'ibex_run', { ...input, call, nowMs: 6789 });
        assert.equal(run.cacheHit, true);
        assert.equal(run.result, call === 'clock' ? '6789' : '1');
      }
      for (const changed of [{ ...input, language: 'ts' }, { ...input, source: input.source + ' ' }]) {
        assert.equal((await ok(client, 'ibex_run', changed)).cacheHit, false);
        assert.equal((await ok(client, 'ibex_check', changed)).cacheHit, true);
      }
    }
  }));

test('LRU eviction removes the least recently used digest and source lookup together', () => withServer(async client => {
  const { cacheEntries } = await ok(client, 'ibex_describe');
  assert.ok(Number.isSafeInteger(cacheEntries) && cacheEntries > 1);
  const program = i => ({ engine: 'v', source: `function read() { return ${i}; }` });
  const entries = [];
  for (let i = 0; i < cacheEntries; i++) {
    const compiled = await ok(client, 'ibex_compile', program(i));
    assert.equal(compiled.cacheHit, false);
    entries.push(compiled.digest);
  }
  const first = await ok(client, 'ibex_run_bytecode', { digest: entries[0], call: 'read' });
  assert.equal(first.result, '0');
  await ok(client, 'ibex_compile', program(cacheEntries));
  await expired(client, entries[1]);
  assert.equal((await ok(client, 'ibex_check', program(0))).cacheHit, true);
  assert.equal((await ok(client, 'ibex_check', program(1))).cacheHit, false);
}));

test('open validates its source or digest and accepted engine', () => withServer(async client => {
  const { digest } = await ok(client, 'ibex_compile', { ...counter, engine: 'expo' });
  for (const args of [{}, { ...counter, digest }, { digest, language: 'ts' }]) {
    await assert.rejects(client.call('ibex_session_open', args), /source|digest/i);
  }
  await failure(client, 'ibex_session_open', { digest }, /Expo-only digest/i);
  await failure(client, 'ibex_session_open', { digest, engine: 'v' }, /digest/i);
  await failure(client, 'ibex_run_bytecode', { digest, engine: 'v' }, /digest/i);
  await assert.rejects(client.call('ibex_session_open', { digest, engine: 'expo' }), /engine/i);
  if (!(await ok(client, 'ibex_describe')).linkedAvailable) {
    for (const name of ['ibex_run', 'ibex_session_open', 'ibex_compile']) {
      await assert.rejects(client.call(name, { ...counter, engine: 'linked' }), /engine/i);
    }
  }
}));

const linkedCounter = {
  engine: 'linked', language: 'ts',
  source: `
    class Counter { #n = 0; next(): number { return ++this.#n; } }
    const counters = new Map([["key", new Counter()]]);
    console.log("ready");
    function next(): number { const n = counters.get("key").next(); console.log(n); return n; }
    function spin() { while (true) {} }
    function clock() { return Date.now(); }
    function fail() { throw new Error("guest failure"); }
  `,
};

function linkedTest(name, run) {
  test(name, t => withServer(async client => {
    if (!(await ok(client, 'ibex_describe')).linkedAvailable) {
      if (process.env.IBEX_REQUIRE_LINKED === '1') assert.fail('Linked build required');
      return t.skip('The local executable lacks the linked runtime');
    }
    await run(client);
  }));
}

linkedTest('shared IBC digest resolves by engine regardless of LRU order', async client => {
  const expo = await ok(client, 'ibex_compile', { ...linkedCounter, engine: 'expo' });
  const { digest } = expo;
  const explicit = { digest, engine: 'linked' };
  await failure(client, 'ibex_session_open', explicit, /digest/i);
  await failure(client, 'ibex_run_bytecode', explicit, /digest/i);
  const linked = await ok(client, 'ibex_compile', linkedCounter);
  assert.equal(linked.digest, digest);
  assert.equal(linked.cacheHit, false);
  assert.equal((await ok(client, 'ibex_describe')).cached, 2);
  for (const engine of ['linked', undefined, 'expo']) {
    const replay = await ok(client, 'ibex_run_bytecode', { digest, engine, call: 'next' });
    assert.equal(replay.engine, engine ?? 'expo');
    assert.equal(replay.result, '1');
  }
  const a = await ok(client, 'ibex_session_open', { digest });
  const b = await ok(client, 'ibex_session_open', explicit);
  assert.equal(a.engine, 'linked');
  assert.equal(b.engine, 'linked');
  assert.equal((await call(client, a.sessionId, 'next')).result, '1');
  assert.equal((await call(client, a.sessionId, 'next')).result, '2');
  assert.equal((await call(client, b.sessionId, 'next')).result, '1');
  for (const { sessionId } of [a, b]) await ok(client, 'ibex_session_close', { sessionId });
});

linkedTest('linked sessions preserve private fields, expose budgets and recover with reset', async client => {
  const opts = { ...linkedCounter, heapMiB: 8, nowMs: 12345, fuel: 1000 };
  const opened = await ok(client, 'ibex_session_open', opts);
  const { sessionId, digest } = opened;
  assert.equal(opened.engine, 'linked');
  assert.equal(opened.format, 'ibc');
  assert.equal(opened.heap.maxHeapBytes, 8 * 1024 * 1024);
  assert.deepEqual(opened.logs.map(e => e.message), ['ready']);
  assert.equal((await call(client, sessionId, 'clock')).result, '12345');
  const first = await call(client, sessionId, 'next');
  assert.equal(first.engine, 'linked');
  assert.deepEqual(first.logs.map(e => e.message), ['1']);
  const replay = await ok(client, 'ibex_run_bytecode', { digest, call: 'next' });
  assert.equal(replay.engine, 'linked');
  assert.equal(replay.result, '1');
  await ok(client, 'ibex_cache_clear');
  await expired(client, digest);
  await failure(client, 'ibex_session_call', { sessionId, call: 'fail' }, /guest failure/);
  assert.equal((await call(client, sessionId, 'next')).result, '2');
  const stopped = await failure(client, 'ibex_session_call', { sessionId, call: 'spin' }, /fuel/i);
  assert.equal(stopped.exitCode, 3);
  assert.equal(stopped.fuelSpent, opts.fuel);
  assert.equal(stopped.error.reason, 'out_of_fuel');
  const reset = await ok(client, 'ibex_session_reset', { sessionId });
  assert.equal(reset.engine, 'linked');
  assert.deepEqual(reset.logs, opened.logs);
  assert.equal((await call(client, sessionId, 'next')).result, '1');
  assert.equal((await ok(client, 'ibex_session_close', { sessionId })).engine, 'linked');
  await failure(client, 'ibex_session_call', { sessionId, call: 'next' }, /session/i);
});

test('startup failure and close release capacity, EOF cleans up all live sessions', async () => {
  const root = mkdtempSync(join(tmpdir(), 'ibex-sessions-test-'));
  const tempKey = process.platform === 'win32' ? 'TEMP' : 'TMPDIR';
  const previous = process.env[tempKey];
  try {
    process.env[tempKey] = root;
    await withServer(async client => {
      const { sessionLimit } = await ok(client, 'ibex_describe');
      assert.equal(sessionLimit, 4);
      const failed = await failure(client, 'ibex_session_open', { source: 'throw "startup failed";' }, /startup failed/);
      assert.equal(failed.sessionId, undefined);
      assert.deepEqual(readdirSync(root), []);

      const ids = new Set();
      for (let i = 0; i < sessionLimit; i++) ids.add((await ok(client, 'ibex_session_open', counter)).sessionId);
      assert.equal(ids.size, sessionLimit);
      await failure(client, 'ibex_session_open', counter, /session limit/i);
      await ok(client, 'ibex_session_close', { sessionId: ids.values().next().value });
      const replacement = await ok(client, 'ibex_session_open', counter);
      assert.ok(!ids.has(replacement.sessionId));
      assert.equal(readdirSync(root).length, sessionLimit);
      // Leave all four workers running. withServer sends EOF and awaits process exit.
    });
    assert.deepEqual(readdirSync(root), []);
  } finally {
    if (previous === undefined) delete process.env[tempKey];
    else process.env[tempKey] = previous;
    rmSync(root, { recursive: true, force: true });
  }
});

test('replays reset globals, seed, budgets and errors while preserving module + call semantics', () =>
  withServer(async client => {
    const { sessionEngines } = await ok(client, 'ibex_describe');
    for (const engine of sessionEngines) {
      const input = { ...counter, engine, seed: 23, nowMs: 13, fuel: 5000 };
      const first = await ok(client, 'ibex_run', { ...input, call: 'next' });
      assert.equal(first.cacheHit, false);
      assert.equal(first.result, '1');
      assert.deepEqual(first.logs.map(e => e.message), ['ready', '1']);
      const replay = { engine, digest: first.digest, seed: 23, nowMs: 13, fuel: 5000 };
      const run = (call, opts = {}) => ok(client, 'ibex_run_bytecode', { ...replay, call, ...opts });
      const before = await run('sample');
      assert.equal((await run('sample')).result, before.result);
      assert.equal((await run('clock')).result, '13');
      assert.equal((await run('clock', { nowMs: 31 })).result, '31');
      assert.equal((await run('clock')).result, '13');
      assert.notEqual((await run('sample', { seed: 19 })).result, before.result);
      const uncalled = await run(undefined);
      assert.deepEqual(uncalled.logs.map(e => e.message), ['ready']);
      const thrown = await client.call('ibex_run_bytecode', { ...replay, call: 'fail' });
      assert.equal(thrown.ok, false);
      assert.equal(thrown.exitCode, 1);
      assert.match(engine === 'linked' ? thrown.error.summary : thrown.error.message, /expected failure/);
      const exhausted = await failure(client, 'ibex_run_bytecode', { ...replay, call: 'spin' }, /fuel/i);
      assert.equal(exhausted.exitCode, 3);
      const again = await run('next');
      assert.equal(again.result, '1');
      assert.deepEqual(again.logs, first.logs);
      assert.equal(again.fuelSpent, first.fuelSpent);
      assert.equal(again.cacheHit, true);
      assert.equal(again.engine, engine);
      assert.equal(again.digest, first.digest);
      assert.equal((await run('sample')).result, before.result);
      const deadline = await client.call('ibex_run_bytecode', {
        ...replay, call: 'spin', fuel: 10000000, timeoutMs: 1,
      });
      assert.equal(deadline.ok, false);
      assert.equal(deadline.exitCode, 4);
      assert.equal((await run('next')).result, '1');
      // Match the old compile-only path byte for byte.
      await ok(client, 'ibex_cache_clear');
      const compiled = await ok(client, 'ibex_compile', { ...counter, engine });
      assert.equal(compiled.digest, first.digest);
    }
  }));

test('an oversized replay is discarded, bounded split responses and later requests still work', () =>
  withServer(async client => {
    const input = { engine: 'v', source: 'function big(){return "x".repeat(525000);} function split(){return "é".repeat(30000);}' };
    const { digest } = await ok(client, 'ibex_compile', input);
    const split = async () => {
      const report = await ok(client, 'ibex_run_bytecode', { digest, call: 'split' });
      assert.equal(report.result, 'é'.repeat(30000));
    };
    await split();
    await failure(client, 'ibex_run_bytecode', { digest, call: 'big' }, /oversized|limit/i);
    await split();
    await failure(client, 'ibex_run', { engine: 'v', source: 'import x from "./local.js"; x();' }, /import|expected|module/i);
  }));

test('the private replay worker retains no files and follows cache eviction, clear and disconnect', async () => {
  const root = mkdtempSync(join(tmpdir(), 'ibex-replay-test-'));
  const key = process.platform === 'win32' ? 'TEMP' : 'TMPDIR';
  const previous = process.env[key];
  const active = () => readdirSync(root).filter(name => name.startsWith('ibex-replay-'));
  try {
    process.env[key] = root;
    await withServer(async client => {
      const { cacheEntries } = await ok(client, 'ibex_describe');
      const input = { ...counter, call: 'next' };
      const { digest } = await ok(client, 'ibex_run', input);
      const workers = active();
      assert.equal(workers.length, 1);
      assert.deepEqual(readdirSync(join(root, workers[0])), []);
      assert.equal((await ok(client, 'ibex_run', input)).cacheHit, true);
      assert.deepEqual(active(), workers);
      for (let i = 0; i < cacheEntries; i++) {
        await ok(client, 'ibex_compile', { engine: 'v', source: String(i) });
      }
      assert.deepEqual(active(), []);
      await expired(client, digest);
      await ok(client, 'ibex_run', input);
      await ok(client, 'ibex_cache_clear');
      assert.deepEqual(active(), []);
      await ok(client, 'ibex_run', input);
      assert.equal(active().length, 1);
    });
    assert.deepEqual(readdirSync(root), []);
  } finally {
    if (previous === undefined) delete process.env[key];
    else process.env[key] = previous;
    rmSync(root, { recursive: true, force: true });
  }
});

test('private V replay consumes only identical calls and stops at mutation, errors and reset', () =>
  withServer(async client => {
    const { sessionId } = await ok(client, 'ibex_session_open', {
      engine: 'v', source: 'const o={x:1};function read(){return o.x;}function change(){return ++o.x;}function fail(){throw "bad";}',
    });
    const first = await call(client, sessionId, 'read');
    assert.equal(first.result, '1');
    for (let i = 0; i < 68; i++) assert.deepEqual(await call(client, sessionId, 'read'), first);
    assert.equal((await call(client, sessionId, 'change')).result, '2');
    assert.equal((await call(client, sessionId, 'read')).result, '2');
    assert.equal((await call(client, sessionId, 'read')).result, '2');
    await failure(client, 'ibex_session_call', { sessionId, call: 'fail' }, /bad/);
    assert.equal((await call(client, sessionId, 'read')).result, '2');
    await assert.rejects(client.call('ibex_session_call', { sessionId, call: 'read', used: 10 }), /Unknown argument/i);
    await ok(client, 'ibex_session_reset', { sessionId });
    assert.deepEqual(await call(client, sessionId, 'read'), first);
    assert.deepEqual(Object.keys(first).sort(),
      ['digest', 'engine', 'error', 'exitCode', 'fuelSpent', 'logs', 'ok', 'result', 'sessionId', 'stage', 'trace']);
    await ok(client, 'ibex_session_close', { sessionId });
  }));

// A deterministic transport probe exercises failed reinitialization without
// relying on a wall-clock timeout or the machine's current load.
test('private session sends only used calls and retires an unpaid realm on reset failure', async () => {
  const { openSession, sessionCommand, shutdown } = await import('./sessions.mjs');
  const probe = `
    import { createInterface } from 'node:readline';
    const report = { ok: true, exitCode: 0, error: null, result: '42', logs: [], trace: [], fuelSpent: 3 };
    console.log(JSON.stringify(report));
    const expected = ['0 {"op":"call","call":"read"}', '2 {"op":"call","call":"other"}', '0 {"op":"reset"}'];
    for await (const line of createInterface({ input: process.stdin })) {
      if (line !== expected.shift()) process.exit(1);
      if (expected.length) console.log('64 ' + JSON.stringify(report));
      else console.log('0 ' + JSON.stringify({ ...report, ok: false, exitCode: 4, error: { message: 'timeout' }}));
    }
  `;
  try {
    const handle = await openSession({ engine: 'v', digest: 'probe', bytes: Buffer.alloc(0) },
      () => ({ file: process.execPath, args: ['--input-type=module', '-e', probe] }), 1000);
    for (const call of ['read', 'read', 'read', 'other', 'other']) {
      assert.equal((await sessionCommand('call', { ...handle, call })).result, '42');
    }
    assert.equal((await sessionCommand('reset', handle)).exitCode, 4);
    await assert.rejects(sessionCommand('call', { ...handle, call: 'read' }), /expired session/);
  } finally {
    shutdown();
  }
});

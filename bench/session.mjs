// Run with Node 24. Each latency spans one serialized request through the
// parsed response, including IPC. Validation and console output are untimed.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
import { once } from 'node:events';
import { readFileSync } from 'node:fs';
import { arch, cpus, platform, release } from 'node:os';
import { join, resolve } from 'node:path';
import { hrtime } from 'node:process';
import { createInterface } from 'node:readline';
import { withServer } from '../mcp/client.mjs';

const quick = process.argv[2] === '--quick';
if (process.argv.length !== (quick ? 3 : 2)) throw new Error('Usage: node bench/session.mjs [--quick]');
const rounds = quick ? 2 : 100;
const warmups = quick ? 1 : 5;
const calls = quick ? 3 : 100;
const expected = 5080;
const root = resolve(import.meta.dirname, '..');
const policy = join(import.meta.dirname, 'workloads/policy.js');
const source = readFileSync(policy, 'utf8');
const hash = data => 'sha256:' + createHash('sha256').update(data).digest('hex');
const sourceHash = hash(source);
const now = hrtime.bigint;
const elapsed = start => Number(now() - start);
const setupNs = {};
const input = { source, language: 'js', heapMiB: 64 };
const started = new Date().toISOString();
process.env.IBEX3_FEEDBACK = 'off';
delete process.env.NODE_COMPILE_CACHE;
delete process.env.NODE_OPTIONS;

function success(report) {
  assert.equal(report.ok, true, report.error?.message);
}

function verify(report) {
  success(report);
  assert.equal(report.exitCode, 0);
  assert.equal(report.result, String(expected));
  assert.deepEqual(report.logs, []);
  assert.ok(!report.logsTruncated && !report.unhandledRejections?.length);
  return Number(report.result);
}

function stats(values) {
  const sorted = values.toSorted((a, b) => a - b);
  const n = sorted.length;
  assert.ok(n > 0 && sorted[0] > 0);
  return {
    medianNs: (sorted[Math.floor((n - 1) / 2)] + sorted[Math.floor(n / 2)]) / 2,
    p95Ns: sorted[Math.ceil(n * 0.95) - 1],
  };
}

const measurements = {};
function record(name, round, times, sum) {
  assert.ok(Number.isSafeInteger(sum));
  assert.equal(sum, expected * times.length);
  if (round < 0) return;
  const mode = measurements[name] ??= { callsPerRound: times.length, elapsedNs: [], checksums: [] };
  assert.equal(mode.elapsedNs.length, round);
  assert.equal(mode.callsPerRound, times.length);
  mode.elapsedNs.push(times);
  mode.checksums.push(sum);
}

async function withJsonLines(name, binary, args, run) {
  const start = now();
  const child = spawn(binary, args, {
    stdio: ['pipe', 'pipe', 'inherit'], timeout: 120_000, killSignal: 'SIGKILL',
  });
  const closed = once(child, 'close');
  const messages = createInterface({ input: child.stdout })[Symbol.asyncIterator]();
  async function read() {
    const { done, value } = await messages.next();
    if (done) throw new Error(name + ' session disconnected');
    return JSON.parse(value);
  }
  function request(args) {
    child.stdin.write(JSON.stringify(args) + '\n');
    return read();
  }
  try {
    const opened = await read();
    setupNs[name] = elapsed(start);
    success(opened);
    await run(() => request({ op: 'call', call: 'quote' }));
    const close = await request({ op: 'close' });
    success(close);
    assert.equal(close.result, 'closed');
    child.stdin.end();
    assert.deepEqual(await closed, [0, null]);
  } finally {
    if (child.exitCode === null && !child.signalCode) child.kill();
    await closed;
  }
}

async function measureSessions(client, engines) {
  const sessions = new Map();
  try {
    for (const engine of engines) {
      const start = now();
      const opened = await client.call('ibex_session_open', { ...input, engine });
      setupNs[engine === 'v' ? 'mcpOpen' : 'linkedMcpOpen'] = elapsed(start);
      success(opened);
      assert.ok(opened.sessionId);
      sessions.set(engine, opened.sessionId);
      assert.equal(opened.engine, engine);
      assert.equal(opened.sourceHash, sourceHash);
    }
    await withJsonLines('vCli', join(root, 'bin/ibex-v'),
      ['session', '--json', '--max-heap-mb', '64', policy], async v => {
        await withJsonLines('nodeCli', process.execPath,
          [join(import.meta.dirname, 'session-node.mjs')], async node => {
            const cases = [
              ['nodeCli', node],
              ['vCli', v],
            ];
            for (const [engine, sessionId] of sessions) {
              const call = () => client.call('ibex_session_call', { sessionId, call: 'quote' });
              cases.push([engine + 'Mcp', call, engine]);
            }
            for (let r = -warmups; r < rounds; r++) {
              for (const [name, call, engine] of cases) {
                const times = [];
                let sum = 0;
                for (let i = 0; i < calls; i++) {
                  const begin = now();
                  const report = await call();
                  times.push(elapsed(begin));
                  sum += verify(report);
                  if (engine) {
                    assert.equal(report.engine, engine);
                    assert.equal(report.sessionId, sessions.get(engine));
                  }
                }
                record(name, r, times, sum);
              }
              // Rotate which process goes first. No requests overlap.
              cases.push(cases.shift());
            }
          });
      });
  } finally {
    for (const sessionId of sessions.values()) {
      success(await client.call('ibex_session_close', { sessionId }));
    }
  }
}

async function measureCache(client) {
  for (let r = -warmups; r < rounds; r++) {
    for (const engine of (r % 2 ? ['v', 'expo'] : ['expo', 'v'])) {
      const args = { ...input, engine, call: 'quote' };
      success(await client.call('ibex_cache_clear', {}));
      let digest;
      for (const hit of [false, true]) {
        const start = now();
        const result = await client.call('ibex_run', args);
        const ns = elapsed(start);
        const value = verify(result);
        assert.equal(result.engine, engine);
        assert.equal(result.sourceHash, sourceHash);
        assert.equal(result.cacheHit, hit);
        if (hit) assert.equal(result.digest, digest);
        else digest = result.digest;
        record(engine + (hit ? 'Hit' : 'Miss'), r, [ns], value);
      }
      const replay = { engine, digest, call: args.call, heapMiB: args.heapMiB };
      const start = now();
      const report = await client.call('ibex_run_bytecode', replay);
      const ns = elapsed(start);
      assert.equal(report.engine, engine);
      record(engine + 'Replay', r, [ns], verify(report));
    }
  }
}

const connected = now();
const sessionEngines = await withServer(async client => {
  setupNs.mcpConnect = elapsed(connected);
  const open = (await client.list()).find(tool => tool.name === 'ibex_session_open');
  const engines = open.inputSchema.properties.engine.enum;
  assert.ok(engines.includes('v'));
  await measureSessions(client, engines);
  await measureCache(client);
  return engines;
});

const summary = {};
for (const [name, { callsPerRound, elapsedNs, checksums }] of Object.entries(measurements)) {
  assert.equal(elapsedNs.length, rounds);
  const times = elapsedNs.flat();
  const checksum = checksums.reduce((a, b) => a + b, 0);
  assert.equal(checksum, expected * rounds * callsPerRound);
  summary[name] = { samples: times.length, checksum, ...stats(times) };
}

const files = ['bin/ibex-v', 'bin/ibex3', 'bin/ibex3c', 'mcp/server.mjs', 'mcp/engines.mjs', 'mcp/sessions.mjs', 'bench/session-node.mjs'];
process.stdout.write(JSON.stringify({
  started, ended: new Date().toISOString(), quick, node: process.version,
  machine: { platform: platform(), release: release(), arch: arch(), cpu: cpus()[0]?.model },
  sha256: Object.fromEntries(files.map(file => [file, hash(readFileSync(join(root, file)))])),
  workload: 'bench/workloads/policy.js', sourceHash, expected, heapMiB: input.heapMiB,
  rounds, warmups, sessionEngines, callsPerSessionRound: calls, cachePairsPerEnginePerRound: 1,
  latency: 'Per request including JSON and IPC. Nearest-rank p95. Setup, cache clear and validation excluded.',
  setupNs, summary, measurements,
}) + '\n');

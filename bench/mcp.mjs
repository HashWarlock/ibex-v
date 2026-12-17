import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { isAbsolute } from 'node:path';
import { hrtime } from 'node:process';
import { withServer } from '../mcp/client.mjs';

const [path, expected, count, skip] = process.argv.slice(2);
const rounds = Number(count);
const warmups = Number(skip);
if (process.argv.length !== 6 || !isAbsolute(path) || !/^-?\d+$/.test(expected) ||
    !/^\d+$/.test(count) || !/^\d+$/.test(skip) || rounds < 1 || !Number.isSafeInteger(rounds + warmups)) {
  throw new Error('Usage: node bench/mcp.mjs ABSOLUTE_JS_PATH EXPECTED_INTEGER ROUNDS WARMUPS');
}
const input = { source: readFileSync(path, 'utf8'), language: 'js' };
const sourceHash = 'sha256:' + createHash('sha256').update(input.source).digest('hex');
const call = 'quote';

const samples = await withServer(async client => {
  const cases = [];
  for (const engine of ['v', 'expo']) {
    const compiled = await client.call('ibex_compile', { ...input, engine });
    assert.equal(compiled.ok, true, compiled.error?.message);
    assert.equal(compiled.engine, engine);
    assert.equal(compiled.sourceHash, sourceHash);
    assert.match(compiled.digest, /^sha256:[0-9a-f]{64}$/);
    assert.ok(compiled.byteLength > 0);
    cases.push(
      { key: engine + '.source', tool: 'ibex_run', engine, args: { ...input, engine, call } },
      { key: engine + '.replay', tool: 'ibex_run_bytecode', engine, args: { digest: compiled.digest, call } },
    );
  }
  cases.push({ key: 'compare', tool: 'ibex_compare', args: { ...input, call } });
  const data = Object.fromEntries(cases.map(({ key }) => [key, []]));

  function validate(report, engine) {
    assert.equal(report.ok, true, report.error?.message);
    assert.equal(report.engine, engine);
    assert.equal(report.sourceHash, sourceHash);
    assert.equal(report.exitCode, 0);
    assert.equal(report.result, expected);
    assert.deepEqual(report.logs, []);
    assert.ok(!report.logsTruncated && !report.unhandledRejections?.length);
  }

  for (let round = 0; round < warmups + rounds; round++) {
    // Rotate the first request so each case occupies every position in five rounds.
    for (let index = 0; index < cases.length; index++) {
      const { key, tool, args, engine } = cases[(round + index) % cases.length];
      const start = hrtime.bigint();
      const result = await client.call(tool, args);
      const ns = Number(hrtime.bigint() - start);
      if (key === 'compare') {
        assert.equal(result.ok, true, result.error?.message);
        validate(result.v, 'v');
        validate(result.expo, 'expo');
        assert.equal(result.match, true);
      } else {
        validate(result, engine);
        if (args.digest) assert.equal(result.digest, args.digest);
      }
      if (round >= warmups) data[key].push(ns);
    }
  }
  return data;
});
console.log(JSON.stringify(samples));

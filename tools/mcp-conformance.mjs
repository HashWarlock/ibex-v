// Offline release test only. Load fixture literals from the three trusted, pinned Expo
// test files and compare ibex_run's ordered console output with each upstream oracle.
// This client, like Expo's harness, executes the fixed reference examples under Node.
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { parseArgs } from 'node:util';
import { runInNewContext } from 'node:vm';
import { withServer } from '../mcp/client.mjs';

const { values, positionals } = parseArgs({
  allowPositionals: true,
  options: { engine: { type: 'string' }, core: { type: 'boolean' } },
});
const engine = values.engine ?? positionals[0] ?? 'expo';
if (!['v', 'linked', 'expo'].includes(engine) || positionals.length > (values.engine ? 0 : 1)) {
  console.error('Usage: node tools/mcp-conformance.mjs [--engine v|linked|expo] [--core]');
  process.exit(2);
}
const suites = [['conformance', 'CASES', 73], ['test262-core', 'CASES', 107]];
if (!values.core) suites.push(['real-libs', 'SINGLE_FILE_SUITES', 4]);

const dir = mkdtempSync(join(tmpdir(), 'ibex-mcp-suite-'));
let total = 0;
let passed = 0;
try {
  await withServer(async client => {
    const run = (await client.list()).find(t => t.name === 'ibex_run');
    if (!run?.inputSchema.properties.engine.enum.includes(engine)) {
      throw new Error('This MCP server does not provide the requested engine: ' + engine);
    }
    for (const [suite, key, count] of suites) {
      const src = readFileSync(join(import.meta.dirname, 'upstream/tests', suite + '.mjs'), 'utf8');
      const index = src.indexOf('const ' + key + ' = [');
      const end = src.lastIndexOf('\n];');
      if (index < 0 || end <= index) throw new Error('Unexpected upstream suite format');
      const tests = runInNewContext(src.slice(index, end + 3) + '\n' + key, {}, { timeout: 1000 });
      if (tests.length !== count) throw new Error('Review fixture changes in ' + suite);
      const previous = passed;
      for (const test of tests) {
        total++;
        let expected = test.expected;
        if (expected === undefined) {
          const file = join(dir, test.name + (test.ts ? '.ts' : '.js'));
          writeFileSync(file, test.src);
          expected = execFileSync(process.execPath, [file], { encoding: 'utf8', timeout: 10000 }).trim();
        }
        const out = await client.call('ibex_run', { source: test.src, language: test.ts ? 'ts' : 'js', engine });
        const actual = out.logs?.map(l => l.message).join('\n').trim();
        if (out.engine === engine && out.ok && out.exitCode === 0 && !out.logsTruncated &&
            !out.unhandledRejections?.length && actual === expected) passed++;
        else console.error(test.name, JSON.stringify({ expected, actual, engine: out.engine,
          error: out.error, truncated: out.logsTruncated, rejections: out.unhandledRejections }).slice(0, 600));
      }
      console.log(suite, (passed - previous) + '/' + count);
    }
  });
} finally {
  rmSync(dir, { recursive: true, force: true });
}
console.log(engine + ' via MCP ibex_run:', passed + '/' + total,
  values.core ? 'core fixtures.' : 'single-source fixtures. Multi-file imports are CLI-only.');
if (passed !== total) process.exitCode = 1;

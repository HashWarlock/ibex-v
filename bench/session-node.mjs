// Persistent Node baseline for bench/session.mjs. Only the checked-in quote
// fixture is run. One request and one response per line, like the native CLI.
import { readFileSync } from 'node:fs';
import { createInterface } from 'node:readline';
import { createContext, runInContext } from 'node:vm';

const path = new URL('./workloads/policy.js', import.meta.url);
const context = createContext();
const initial = runInContext(readFileSync(path, 'utf8'), context, { filename: path.pathname });
const quote = runInContext('quote', context);

function reply(value) {
  process.stdout.write(JSON.stringify({
    ok: true, exitCode: 0, logs: [], trace: [], fuelSpent: 0, result: String(value), error: null,
  }) + '\n');
}

reply(initial);
for await (const line of createInterface({ input: process.stdin })) {
  const { op, call } = JSON.parse(line);
  if (op === 'close') {
    reply('closed');
    break;
  }
  if (op !== 'call' || call !== 'quote') throw new Error('Expected a quote call');
  reply(quote());
}

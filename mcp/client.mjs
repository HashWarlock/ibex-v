// Small local test client for the bundled server. One outstanding request at a time.
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { join } from 'node:path';
import { createInterface } from 'node:readline';

export async function withServer(run) {
  const proc = spawn(process.execPath, [join(import.meta.dirname, 'server.mjs')], {
    stdio: ['pipe', 'pipe', 'inherit'],
  });
  const exit = once(proc, 'close');
  const messages = createInterface({ input: proc.stdout });
  const pending = [];
  let disconnected = false;
  messages.on('line', line => {
    const request = pending.shift();
    if (!request) {
      proc.kill();
      return;
    }
    try {
      const message = JSON.parse(line);
      if (message.id !== request.id) throw new Error('Unexpected response ID');
      if (message.error) throw new Error(message.error.message);
      request.resolve(message.result);
    } catch (error) {
      request.reject(error);
    }
  });
  messages.once('close', () => {
    disconnected = true;
    for (const request of pending.splice(0)) request.reject(new Error('Server disconnected'));
  });
  let id = 0;
  const write = message => proc.stdin.write(JSON.stringify({ jsonrpc: '2.0', ...message }) + '\n');
  function request(method, params = {}) {
    return new Promise((resolve, reject) => {
      if (disconnected) throw new Error('Server disconnected');
      write({ id: ++id, method, params });
      pending.push({ id, resolve, reject });
    });
  }
  try {
    await request('initialize', { protocolVersion: '2025-11-25', clientInfo: { name: 'ibex-probe', version: '0.6.0' }, capabilities: {} });
    write({ method: 'notifications/initialized' });
    return await run({
      list: async () => (await request('tools/list')).tools,
      call: async (name, args) => (await request('tools/call', { name, arguments: args })).structuredContent,
    });
  } finally {
    proc.stdin.end();
    await exit;
  }
}

if (import.meta.main) {
  const [, , name = 'list', json = '{}'] = process.argv;
  try {
    const data = await withServer(c => name === 'list' ? c.list() : c.call(name, JSON.parse(json)));
    console.log(JSON.stringify(data, null, 2));
    if (data.ok === false) process.exitCode = 1;
  } catch (err) {
    console.error(err.message);
    process.exitCode = 2;
  }
}

// A handle owns exactly one child VM. The stdio dispatcher serializes requests.
import { spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { mkdtempSync, readFileSync, rmSync, unlinkSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';

export const sessionLimit = 4;
export const idleMs = 300000;
const sessions = new Map();
let replay;

class Worker {
  constructor(id, dir, command, meta, timeoutMs) {
    this.privateSession = Boolean(id && meta?.engine === 'v');
    this.timeoutMs = timeoutMs;
    this.id = id;
    this.dir = dir;
    this.meta = meta;
    this.child = spawn(command.file, command.args, {
      cwd: dir, env: command.env, stdio: ['pipe', 'pipe', 'ignore'],
    });
    this.child.on('error', err => this.dispose('Session worker failed: ' + err.code));
    this.child.stdin.on('error', () => this.dispose('Session input closed'));
    this.child.stdout.on('error', () => this.dispose('Session output closed'));
    this.child.once('close', () => this.dispose('Session worker exited'));
    this.child.stdout.on('data', chunk => this.read(chunk));
    this.parts = null;
    this.size = 0;
  }

  request(command) {
    if (this.disposed || this.pending) throw new Error('Session unavailable');
    let prefix = '';
    if (command && this.privateSession) {
      const start = performance.now();
      const credit = this.credit;
      if (this.child.exitCode !== null || this.child.signalCode || this.child.killed ||
          !this.child.stdin.writable || this.child.stdout.destroyed || start - this.activeAt >= idleMs) {
        this.dispose('Session unavailable');
        throw new Error('Session unavailable');
      }
      // A certificate belongs to one live worker and its immutable program
      // and controls. Only the next identical call may consume it.
      if (command.op === 'call' && credit && credit.name === command.call &&
          credit.digest === this.meta.digest && credit.used < credit.limit &&
          performance.now() - start < this.timeoutMs) {
        credit.used++;
        this.activeAt = start;
        this.idle.refresh();
        return credit.report;
      }
      const used = command.op === 'call' && credit ? credit.used : 0;
      prefix = used + ' ';
      this.credit = null;
    }
    return new Promise((resolve, reject) => {
      this.pending = { resolve, reject, command };
      if (this.timer) this.timer.refresh();
      else this.timer = setTimeout(() => {
        if (this.pending) this.dispose('Session deadline exceeded');
      }, 5000);
      if (command) this.child.stdin.write(prefix + JSON.stringify(command) + '\n');
    });
  }

  read(chunk) {
    this.size += chunk.length;
    if (!this.pending || this.size > 512 * 1024) return this.dispose('Invalid or oversized session output');
    const end = chunk.indexOf(10);
    if (end < 0) {
      (this.parts ??= []).push(chunk);
      return;
    }
    if (end !== chunk.length - 1) return this.dispose('Unexpected extra session output');
    let report;
    try {
      if (this.parts) {
        this.parts.push(chunk);
        chunk = Buffer.concat(this.parts, this.size);
      }
      let line = chunk.toString();
      let limit = 0;
      const command = this.pending.command;
      if (this.privateSession && command) {
        const end = line.indexOf(' ');
        if (end < 1 || end > 2 || !/^(0|[1-9][0-9]?)$/.test(line.slice(0, end))) throw new Error();
        limit = Number(line.slice(0, end));
        if (limit > 64) throw new Error();
        line = line.slice(end + 1);
      }
      report = JSON.parse(line);
      if (typeof report?.ok !== 'boolean' || !Number.isInteger(report.exitCode) ||
          report.ok !== (report.exitCode === 0)) throw new Error();
      if (limit) {
        if (command.op !== 'call' || !report.ok || report.error !== null ||
            !Number.isSafeInteger(report.fuelSpent) || report.fuelSpent <= 0 ||
            typeof report.result !== 'string' || typeof command.call !== 'string' ||
            !Array.isArray(report.logs) || report.logs.length ||
            !Array.isArray(report.trace) || report.trace.length) throw new Error();
        this.credit = { name: command.call, digest: this.meta.digest, report, used: 0, limit };
      }
    } catch {
      return this.dispose('Invalid session report');
    }
    this.parts = null;
    this.size = 0;
    const { resolve } = this.pending;
    this.pending = null;
    this.activeAt = performance.now();
    if (this.idle) this.idle.refresh();
    else this.idle = setTimeout(() => {
      if (!this.pending) this.dispose('Session expired');
    }, idleMs).unref();
    resolve(report);
  }

  dispose(message) {
    if (this.disposed) return;
    this.disposed = true;
    if (replay === this) replay = undefined;
    sessions.delete(this.id);
    clearTimeout(this.timer);
    clearTimeout(this.idle);
    this.pending?.reject(new Error(message));
    this.pending = null;
    this.child.stdin.destroy();
    if (this.child.exitCode === null && !this.child.signalCode) this.child.kill('SIGKILL');
    rmSync(this.dir, { recursive: true, force: true });
  }
}

// One private replay process per connection. It retains only one decoded
// artifact, creates a new realm per turn, and never has a public session ID.
// Recycle proactively well before its cumulative five-second CPU limit.
export function dropReplay(digest) {
  if (replay && (!digest || replay.digest === digest)) replay.dispose('Replay ended');
}

export async function replayRun(entry, flags, call, source, commandFor, compiled) {
  const key = JSON.stringify(flags);
  if (replay && (replay.digest !== entry.digest || replay.key !== key ||
      replay.turns >= 128 || replay.activeMs >= 1000)) dropReplay();
  if (!replay) {
    const dir = mkdtempSync(join(tmpdir(), 'ibex-replay-'));
    try {
      const file = entry.bytes ? 'program.' + entry.format : 'input.js';
      const start = performance.now();
      writeFileSync(join(dir, file), entry.bytes ?? source, { mode: 0o600 });
      replay = new Worker(null, dir, commandFor(dir, file));
      const initial = await replay.request();
      if (!initial.ok) {
        dropReplay();
        const { bytes, ...meta } = entry;
        return { ...meta, ...initial };
      }
      if (initial.result !== 'ready') throw new Error('Invalid replay startup response');
      unlinkSync(join(dir, file));
      if (!entry.bytes) {
        const bytes = readFileSync(join(dir, 'compiled/program.vib'));
        rmSync(join(dir, 'compiled'), { recursive: true, force: true });
        entry = compiled(bytes);
      }
      replay.digest = entry.digest;
      replay.key = key;
      replay.turns = 0;
      replay.activeMs = performance.now() - start;
    } catch (error) {
      dropReplay();
      rmSync(dir, { recursive: true, force: true });
      throw error;
    }
  }
  const worker = replay;
  const start = performance.now();
  const report = await worker.request(call ? { op: 'call', call } : { op: 'reset' });
  worker.turns++;
  worker.activeMs += performance.now() - start;
  const { bytes, ...meta } = entry;
  return { ...meta, stage: 'run', ...report };
}

export async function openSession(entry, commandFor, timeoutMs) {
  if (entry.engine !== 'v' && entry.engine !== 'linked') throw new Error('Invalid session engine');
  if (sessions.size >= sessionLimit) throw new Error('Session limit reached. Close a session first.');
  const { bytes, ...meta } = entry;
  const dir = mkdtempSync(join(tmpdir(), 'ibex-session-'));
  const id = randomUUID();
  let worker;
  try {
    const file = entry.engine === 'v' ? 'program.vib' : 'program.ibc';
    writeFileSync(join(dir, file), bytes, { mode: 0o600 });
    worker = new Worker(id, dir, commandFor(dir, file), meta, timeoutMs);
    sessions.set(id, worker);
    const initial = await worker.request();
    if (!initial.ok) {
      worker.dispose();
      return { ...meta, stage: 'open', ...initial };
    }
    return { ...meta, sessionId: id, stage: 'open', ...initial };
  } catch (error) {
    if (worker) worker.dispose();
    else rmSync(dir, { recursive: true, force: true });
    throw error;
  }
}

export async function sessionCommand(op, { sessionId, call }) {
  const worker = sessions.get(sessionId);
  if (!worker) throw new Error('Unknown or expired session');
  try {
    const report = await worker.request({ op, call });
    // Reset discards unsettled calls with the old realm. If reinitialization
    // fails, that realm cannot safely resume with its old allocation budget.
    if (op === 'reset' && worker.privateSession && !report.ok) worker.dispose();
    return { engine: worker.meta.engine, digest: worker.meta.digest, sessionId, stage: op, ...report };
  } finally {
    if (op === 'close') worker.dispose();
  }
}

export function shutdown() {
  dropReplay();
  for (const worker of sessions.values()) worker.dispose('MCP disconnected');
}

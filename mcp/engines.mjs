// Only preselected local executables, inline source and process-local compiled artifacts.
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';

import { dropReplay, replayRun, openSession, sessionCommand, sessionLimit, idleMs } from './sessions.mjs';

const bin = resolve(import.meta.dirname, '../bin');
const revision = 'd6968a41acdacf3c0c6f3066ce72da7a62c7573b';
const limiter = process.platform === 'linux' && existsSync('/usr/bin/prlimit');
const maxArtifact = 512 * 1024;
const linkedAvailable = probeLinked();
const formats = linkedAvailable ? { expo: 'ibc', v: 'vib', linked: 'ibc' } : { expo: 'ibc', v: 'vib' };
export const engines = Object.keys(formats);
export const sessionEngines = engines.filter(engine => engine !== 'expo');
const cacheEntries = 8;
const cache = new Map(); // LRU, keyed by parser mode and source, never VM state.
function remember(key, entry) {
  cache.delete(key);
  cache.set(key, entry);
  if (cache.size > cacheEntries) {
    const oldest = cache.keys().next().value;
    dropReplay(cache.get(oldest).digest);
    cache.delete(oldest);
  }
  return entry;
}

function byDigest({ digest, engine }, session = false) {
  // Expo and linked can produce identical IBC. Never let LRU order select
  // the runtime. Prefer Expo for replay and exclude it for persistent calls.
  const matches = [...cache].reverse().filter(([, entry]) => entry.digest === digest);
  if (!matches.length) throw new Error('Unknown or expired digest. Compile in this MCP connection first.');
  for (const candidate of engine ? [engine] : session ? sessionEngines : engines) {
    const hit = matches.find(([, entry]) => entry.engine === candidate);
    if (hit) return { ...remember(...hit), cacheHit: true };
  }
  if (engine) throw new Error('No cached digest for engine ' + engine + '. Compile with that engine first.');
  throw new Error('Cannot open an Expo-only digest. Compile for a session engine: ' + sessionEngines.join(', '));
}
const hash = data => 'sha256:' + createHash('sha256').update(data).digest('hex');
export const defaults = { fuel: 1000000, timeoutMs: 1000, heapMiB: 32, seed: 1, nowMs: 0 };

function command(cwd, name, args, persistent = false) {
  const exe = join(bin, name);
  // Linux RLIMIT_CPU counts CPU across the entire worker lifetime.
  return {
    file: limiter ? '/usr/bin/prlimit' : exe,
    args: limiter ? ['--core=0', persistent ? '--cpu=60' : '--cpu=5', '--as=1073741824', '--fsize=1048576', '--', exe, ...args] : args,
    env: { HOME: cwd, TMPDIR: cwd, LANG: 'C.UTF-8', IBEX3_FEEDBACK: 'off' },
  };
}

function child(cwd, name, args, input = '') {
  const cmd = command(cwd, name, args);
  const proc = spawnSync(cmd.file, cmd.args, { cwd, input, env: cmd.env, timeout: 5000,
    killSignal: 'SIGKILL', maxBuffer: 512 * 1024 });
  if (proc.error) throw new Error(name + ' failed (' + proc.error.code + '). Check the executable, timeout and 512 KiB output limit.');
  if (proc.signal) throw new Error(name + ' stopped by ' + proc.signal);
  return { status: proc.status, stdout: proc.stdout.toString().trim(), stderr: proc.stderr.toString().trim() };
}

// A V build can omit the linked runtime. Test the executable once per
// connection so tools/list advertises only the engines this build supports.
function probeLinked() {
  const cwd = mkdtempSync(join(tmpdir(), 'ibex-probe-'));
  try {
    const proc = child(cwd, 'ibex-v', ['--engine', 'linked', '--json', '--describe']);
    return proc.status === 0 && JSON.parse(proc.stdout).ok === true;
  } catch {
    return false;
  } finally {
    rmSync(cwd, { recursive: true, force: true });
  }
}

function report(proc) {
  const value = proc.stdout || proc.stderr;
  try {
    const parsed = JSON.parse(value);
    if (typeof parsed?.ok === 'boolean' && parsed.ok === (proc.status === 0)) {
      return { ...parsed, exitCode: proc.status };
    }
  } catch { /* OS and compiler diagnostics can be plain text. */ }
  return { ok: false, exitCode: proc.status, error: { message: value || 'Missing engine report' } };
}

function artifact(key, out, bytes) {
  if (!bytes.length || bytes.length > maxArtifact) throw new Error('Bytecode must be 1 to 524288 bytes');
  return remember(key, { ...out, ok: true, bytes, byteLength: bytes.length, digest: hash(bytes) });
}

function compile(cwd, engine, args, disassemble) {
  const format = formats[engine];
  const file = 'program.' + format;
  const lang = args.language ?? 'ts';
  const sourceHash = hash(args.source);
  const key = [engine, lang, sourceHash].join('/');
  if (!disassemble && cache.has(key)) return { ...remember(key, cache.get(key)), cacheHit: true };
  // Expo's stdin compiler has no file resolver. Never pass a client-supplied path.
  const proc = format === 'ibc'
    ? child(cwd, 'ibex3c', ['-', '--filename', 'input.' + lang,
        ...(lang === 'ts' ? ['--typescript'] : []), '--max-ast-depth', '256', '--json',
        ...(disassemble ? ['--disasm'] : []), '-o', file], args.source)
    : child(cwd, 'ibex-v', disassemble ? ['disassemble', '--json', '-'] :
        ['compile', '--json', '-', '-o', file], args.source);
  const out = { engine, format, stage: 'compile', sourceHash, cacheHit: false };
  if (proc.status !== 0) return { ...out, ...report(proc) };
  if (disassemble) {
    const listing = format === 'ibc' ? proc.stdout : report(proc).result;
    if (!listing) throw new Error('Missing disassembly');
    return { ...out, ok: true, listing };
  }
  return artifact(key, out, readFileSync(join(cwd, file)));
}

function runtimeFlags(engine, args, session = false) {
  const cfg = { ...defaults, ...args };
  const flags = engine === 'linked' ? ['--engine', 'linked'] : [];
  if (session) {
    flags.push('session');
    if (engine === 'v') flags.push('--mcp-session');
  }
  flags.push('--json', '--fuel', String(cfg.fuel), '--seed', String(cfg.seed),
    '--now-ms', String(cfg.nowMs), '--timeout-ms', String(cfg.timeoutMs),
    '--max-heap-mb', String(cfg.heapMiB));
  if (cfg.call) flags.push('--call', cfg.call);
  return flags;
}

function run(cwd, compiled, args) {
  if (!compiled.ok) return compiled;
  const { bytes, ...meta } = compiled;
  const flags = runtimeFlags(meta.engine, args);
  const file = 'program.' + meta.format;
  writeFileSync(join(cwd, file), bytes);
  const proc = child(cwd, meta.engine === 'expo' ? 'ibex3' : 'ibex-v', [...flags, file]);
  return { ...meta, stage: 'run', ...report(proc) };
}

async function fresh(engine, args, entry) {
  let key;
  if (!entry) {
    const sourceHash = hash(args.source);
    key = [engine, args.language ?? 'ts', sourceHash].join('/');
    if (cache.has(key)) {
      entry = { ...remember(key, cache.get(key)), cacheHit: true };
    } else if (engine === 'v') {
      // The native worker can compile and run in a single launch. It publishes
      // the artifact first so a failed guest still leaves a valid compilation.
      entry = { engine, format: 'vib', stage: 'compile', sourceHash, cacheHit: false };
    } else {
      const dir = mkdtempSync(join(tmpdir(), 'ibex-mcp-'));
      try { entry = compile(dir, engine, args); }
      finally { rmSync(dir, { recursive: true, force: true }); }
      if (!entry.ok) return entry;
    }
  }
  const flags = runtimeFlags(engine, { ...args, call: undefined });
  return replayRun(entry, flags, args.call, args.source,
    (dir, file) => command(dir, 'ibex-v', ['--mcp-worker', ...flags, file]),
    bytes => artifact(key, entry, bytes));
}

async function compare(args) {
  const v = await fresh('v', args);
  const expo = await invoke('ibex_run', { ...args, engine: 'expo' });
  const sameLogs = JSON.stringify(v.logs?.map(e => [e.level, e.message])) ===
    JSON.stringify(expo.logs?.map(e => [e.level, e.message]));
  const match = v.ok && expo.ok && !expo.logsTruncated && !expo.unhandledRejections?.length &&
    sameLogs && v.result === expo.result;
  return { ok: true, match, sameLogs, sameResult: v.ok && expo.ok && v.result === expo.result, v, expo };
}

export function invoke(name, args) {
  if (name === 'ibex_cache_clear') {
    const cleared = cache.size;
    dropReplay();
    cache.clear();
    return { ok: true, cleared };
  }
  if (name.startsWith('ibex_session_') && name !== 'ibex_session_open')
    return sessionCommand(name.slice('ibex_session_'.length), args);
  if (name === 'ibex_compare') return compare(args);
  const entry = name === 'ibex_run_bytecode' ? byDigest(args) : null;
  const engine = entry?.engine ?? args.engine ?? 'expo';
  if ((entry || name === 'ibex_run') && engine !== 'expo') return fresh(engine, args, entry);
  const cwd = mkdtempSync(join(tmpdir(), 'ibex-mcp-'));
  try {
    if (name === 'ibex_describe') {
      const versions = {};
      for (const exe of ['ibex-v', 'ibex3', 'ibex3c']) {
        const p = child(cwd, exe, ['--version']);
        if (p.status !== 0) throw new Error('Cannot start ' + exe + '. ' + p.stderr);
        versions[exe] = p.stdout;
      }
      return { ok: true, versions, revision, defaultEngine: 'expo', defaultSessionEngine: 'v', formats, defaults,
        sourceBytes: 65536, maxArtifact, cacheEntries, cached: cache.size, sessionLimit, sessionIdleMs: idleMs,
        engines, sessionEngines, linkedAvailable, linuxPrlimit: limiter,
        guidance: 'Use call with a named function for comparable results. V supports a subset. Expo returns undefined at module scope.' };
    }
    if (entry) return run(cwd, entry, args);
    if (name === 'ibex_session_open') {
      const entry = args.digest ? byDigest(args, true) : compile(cwd, args.engine ?? 'v', args);
      if (!entry.ok) return entry;
      return openSession(entry, (dir, file) => command(dir, 'ibex-v',
        [...runtimeFlags(entry.engine, args, true), file], true), args.timeoutMs ?? defaults.timeoutMs);
    }
    const compiled = compile(cwd, engine, args, name === 'ibex_disassemble');
    if (!compiled.ok || name === 'ibex_disassemble') return compiled;
    if (name === 'ibex_run') return run(cwd, compiled, args);
    const { bytes, ...meta } = compiled;
    if (name === 'ibex_compile' && args.includeBytes) meta.base64 = bytes.toString('base64');
    return meta;
  } finally {
    rmSync(cwd, { recursive: true, force: true });
  }
}

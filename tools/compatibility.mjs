// Node 24+, no npm install. Run from any directory with the three local binaries built.
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { parseArgs } from 'node:util'

const { values: { strict, json, help } } = parseArgs({ options: {
  strict: { type: 'boolean', default: false }, json: { type: 'boolean' }, help: { type: 'boolean' },
} })
if (help) {
  console.log('node tools/compatibility.mjs [--strict] [--json]\n' +
    'Compare Ibex V source and VIB with Expo IBC. Unexpected results exit 1.\n' +
    'Use --strict to fail on documented differences too, or --json for a machine-readable report.')
  process.exit(0)
}

const root = resolve(import.meta.dirname, '..')
const binary = name => join(root, 'bin', name + (process.platform === 'win32' ? '.exe' : ''))
const missing = ['ibex-v', 'ibex3c', 'ibex3'].filter(name => !existsSync(binary(name)))
if (missing.length) {
  console.error('Missing ' + missing.join(', ') +
    '. From the project root run `mise run build` and `sh tools/build-expo.sh`.')
  process.exit(2)
}

const ok = (result, logs = []) => ({ exitCode: 0, result, logs, error: null })
const failure = (exitCode, error, logs = []) => ({ exitCode, result: null, logs, error })
const log = (level, message) => ({ level, message })
const routes = readFileSync(join(root, 'examples/routes.ts'), 'utf8')

// Each fixture checks a fixed answer as well as comparing engines. Use explicit
// primitive returns so that object inspection styles do not affect the result.
const shared = [
  ['arithmetic.js', 'return (2 ** 3 ** 2) + ((-1 >>> 28) ^ 3)', ok('524')],
  ['coercion.js', 'return [0 == false, 0 === false, Number("12")+3, !NaN].join("/")', ok('true/false/15/true')],
  ['short-circuit.js', 'let x=0; false && ++x; true || ++x; return (0 ?? ++x) + x', ok('0')],
  ['optional-chain.js', 'const o={id:0}; return (o?.id ?? 7) + (o.none?.id ?? 4)', ok('4')],
  ['closure.js', 'const make = n => () => ++n; const next=make(3); return next()+next()', ok('9')],
  ['loop-captures.js', 'const f=[]; for(let i=0;i<4;i++) f.push(()=>i); return f[0]() + f[3]()', ok('3')],
  ['loop-control.js', 'let n=0; for(const v of [1,2,3,4,5]) { if(v===2) continue; if(v>3) break; n+=v } return n', ok('4')],
  ['arrays.js', 'return [1,2,3,4].filter(n=>n%2===0).map(n=>n*n).reduce((a,b)=>a+b,0)', ok('20')],
  ['alias.js', 'const obj={x:[2]}; const a=obj.x; let i=0; a[i++]++; return obj.x[0]+i', ok('4')],
  ['json.js', `const item=JSON.parse('{"data":[1,2]}'); item.data.push(3); return JSON.stringify(item)`,
    ok('{"data":[1,2,3]}')],
  ['text.js', 'const s="  oak  ".trim().toUpperCase(); return `λ/${s}/${s.slice(1)}`', ok('λ/OAK/AK')],
  ['math.js', 'return Math.max(Math.floor(17.9), Math.abs(-9)) + Math.sqrt(81)', ok('26')],
  ['clock.js', 'console.log("now", Date.now()); return Date.now()', ok('1700000000000', [log('log', 'now 1700000000000')])],
  ['seed.js', 'return [Math.random(),Math.random(),Math.random()].join(",")',
    ok('4.1068970446644926e-10,0.4375271243370712,0.7552509159009609')],
  ['console.js', 'console.info("a"); console.warn("b"); console.error("c"); return true',
    ok('true', [log('info', 'a'), log('warn', 'b'), log('error', 'c')])],
  ['routes.ts', 'return route.minutes', ok('15', [log('log', 'Take Pines (15 min)')]), routes],
  ['recursion.ts', 'return fib(10)', ok('55'), 'function fib(n:number):number { return n<2?n:fib(n-1)+fib(n-2) }'],
  ['default-parameters.ts', 'return sum()+sum(1,0)', ok('6'), 'function sum(a:number=2,b:number=a+1){ return a+b }'],
  ['generic.ts', 'const id = <T>(value:T):T => value; return id<number>(42)', ok('42')],
  ['thrown.js', 'console.warn("starting"); throw "denied"', failure(1, 'thrown', [log('warn', 'starting')])],
  ['module-fuel.js', 'return 1', failure(3, 'fuel'), 'while(true) {}'],
  ['classes.js', 'class Counter { constructor(n){ this.n=n } next(){return ++this.n} } return new Counter(41).next()', ok('42')],
  ['exceptions.js', 'try { throw new Error("caught") } catch (e) { return e.message }', ok('caught')],
  ['destructuring.js', 'const [head,...tail]=[1,2,3]; return [head,...tail].join("-")', ok('1-2-3')],
  ['typed-array.js', 'const bytes=new Uint8Array(2); bytes[0]=257; bytes[1]=41; return bytes[0]+bytes[1]', ok('42')],
]

// The pinned Expo CLI reports fuel exhaustion in --call as a thrown value.
// Require both specific outcomes, never just any difference. The module-level
// case above separately checks that both engines signal fuel exhaustion.
const differences = [
  ['call-fuel.js', 'while(true) {}', failure(3, 'fuel'), failure(1, 'thrown')],
]

const work = mkdtempSync(join(tmpdir(), 'ibex-compat-'))
function run(name, args, expectSuccess = true) {
  const p = spawnSync(binary(name), args, {
    cwd: work, encoding: 'utf8', timeout: 10000,
    env: { ...process.env, IBEX3_FEEDBACK: 'off' },
  })
  if (p.error || p.signal || (expectSuccess && p.status !== 0)) {
    throw Error(`${name} ${args.join(' ')} failed (${p.error?.message ?? p.signal ?? p.status})\n${p.stderr || p.stdout || ''}`)
  }
  return p
}

function evaluate(name, file, fuel, useExpo = false) {
  const args = ['--json', '--call', 'probe', '--now-ms', '1700000000000', '--seed', '7', '--fuel', fuel, file]
  if (useExpo) args.unshift('--engine=expo')
  const { stdout, stderr, status } = run(name, args, false)
  let r
  try {
    r = JSON.parse(stdout)
  } catch {
    throw Error(`${name} failed to emit JSON (status ${status})\n${stderr}\n${stdout}`)
  }
  assert.equal(r.exitCode, status, name + ' exit code disagrees with its JSON report')
  assert.equal(r.ok, status === 0, name + ' ok disagrees with exit code')
  assert.equal(r.error === null, r.ok, name + ' error disagrees with ok')
  assert.ok(!r.logsTruncated && !r.unhandledRejections?.length, name + ' incomplete execution report')
  const error = r.error?.reason === 'out_of_fuel' ? 'fuel' : r.error?.kind ?? null
  return { exitCode: status, result: r.result, logs: r.logs, error }
}

function compile(name, file, suffix, magic) {
  const output = file + suffix
  const args = name === 'ibex3c' ? ['--script', ...(file.endsWith('.ts') ? ['--typescript'] : [])] : ['compile']
  run(name, [...args, file, '-o', output])
  const bytes = readFileSync(join(work, output))
  assert.equal(bytes.subarray(0, 4).toString('latin1'), magic, name + ' bytecode header')
  return output
}

const results = []
let expoPassed = 0
function check(group, [file, body, expected, extra = '']) {
  const row = { group, file }
  const prelude = group === 'difference' ? '' : extra
  const source = prelude + '\nfunction probe() { ' + body + ' }\n'
  const fuel = file.endsWith('-fuel.js') ? '500' : '1000000'
  try {
    writeFileSync(join(work, file), source)
    const ibc = compile('ibex3c', file, '.ibc', 'IBC0')
    row.expo = evaluate('ibex3', ibc, fuel)
    row.viaSource = evaluate('ibex-v', file, fuel, true)
    row.viaIbc = evaluate('ibex-v', ibc, fuel, true)
    assert.deepEqual(row.viaSource, row.expo, 'Expo wrapper source differs from direct IBC')
    assert.deepEqual(row.viaIbc, row.expo, 'Expo wrapper IBC differs from direct IBC')
    expoPassed++
    row.v = evaluate('ibex-v', file, fuel)
    const vib = compile('ibex-v', file, '.vib', 'VIB\0')
    row.vib = evaluate('ibex-v', vib, fuel)
    assert.deepEqual(row.vib, row.v, 'VIB differs from V source')
    if (group === 'shared') assert.deepEqual(row.v, row.expo, 'V source and Expo IBC disagree')
    assert.deepEqual(row.v, expected, 'unexpected V source behavior')
    assert.deepEqual(row.expo, group === 'difference' ? extra : expected, 'unexpected Expo IBC behavior')
    if (file === 'seed.js') assert.deepEqual(evaluate('ibex3', ibc, fuel), row.expo, 'unstable Expo seed')
    row.status = group === 'difference' ? 'DIFF' : 'PASS'
  } catch (e) {
    row.status = 'FAIL'
    row.problem = e.message
    row.expected = expected
    if (group === 'difference') row.expectedExpo = extra
    row.source = source.trim()
  }
  results.push(row)
}

try {
  const versions = Object.fromEntries(['ibex-v', 'ibex3c', 'ibex3'].map(name => [name, run(name, ['--version']).stdout.trim()]))
  for (const fixture of shared) check('shared', fixture)
  for (const fixture of differences) check('difference', fixture)

  const count = (group, status) => results.filter(x => x.group === group && x.status === status).length
  const failures = results.filter(x => x.status === 'FAIL').length
  const known = count('difference', 'DIFF')
  const summary = {
    matched: count('shared', 'PASS'), shared: shared.length + differences.length,
    expoPassed, expoChecks: results.length,
    knownDifferences: known, failures,
  }
  if (json) {
    console.log(JSON.stringify({ versions, strict, summary, results }, null, 2))
  } else {
    console.log(versions)
    console.log('Shared cases compare V source and VIB against direct Expo IBC.')
    console.log('Each case also checks --engine=expo source and IBC against direct Expo IBC.')
    console.log('Checked fields include exit codes, displayed results, ordered logs and error categories.')
    console.log('Fuel counts, stack formatting, memory and timings are excluded.')
    for (const row of results) {
      console.log(row.status, row.group, row.file)
      if (row.status !== 'PASS') console.log(JSON.stringify(row, null, 2))
    }
    console.log(`${summary.matched}/${summary.shared} shared matches, ${known} documented difference${known === 1 ? '' : 's'}, ${summary.expoPassed}/${summary.expoChecks} Expo wrapper passes, ${failures} unexpected failures`)
  }
  if (failures || (strict && known)) process.exitCode = 1
} finally {
  rmSync(work, { recursive: true, force: true })
}

// Optional smoke test: mise run build && node tools/compare.mjs
import { execFileSync } from 'node:child_process'
import { existsSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

const executable = process.platform === 'win32' ? 'ibex-v.exe' : 'ibex-v'
const ibex = fileURLToPath(new URL('../bin/' + executable, import.meta.url))
if (!existsSync(ibex)) {
  console.error('Build Ibex V first with `mise run build`.')
  process.exit(1)
}

const values = [
  'null', 'undefined', 'true', 'false', '0', '-0', '1', '-2', '40.1', '-1e40',
  'NaN', 'Infinity', '"03"', '"abc"', '""', '[1,2]', '[]', '{}', '"🐐"', '"\uFFFF"',
]
const operators = [
  '+', '-', '*', '/', '%', '**', '==', '===', '!=', '!==', '>', '<', '>=',
  '<=', '^', '|', '&', '>>', '<<', '>>>', '&&', '||', '??',
]

// Compare the same expressions after JS string coercion, independent of how
// each console pretty-prints arrays and objects. Keep blank results intact.
function run(engine, expressions) {
  const input = expressions.map(expr => `console.log("" + (${expr}));\n`).join('')
  const output = execFileSync(engine, ['-'], { input, encoding: 'utf8', timeout: 30000 })
  const lines = output.replaceAll('\r\n', '\n').split('\n')
  if (lines.pop() !== '' || lines.length !== expressions.length) {
    throw new Error(`${engine} did not print exactly one line per expression`)
  }
  return lines
}

let checked = 0
let failed = 0
for (const op of operators) {
  const expressions = values.flatMap(x => values.map(y => `(${x}) ${op} (${y})`))
  const expected = run(process.execPath, expressions)
  const actual = run(ibex, expressions)
  for (const [i, expr] of expressions.entries()) {
    checked++
    if (expected[i] === actual[i]) continue
    if (++failed <= 10) {
      console.error(expr, { node: expected[i], ibex: actual[i] })
    }
  }
}
console.log(`${checked} expressions compared with Node ${process.version}, ${failed} mismatches`)
if (failed) process.exitCode = 1

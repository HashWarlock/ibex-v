import { readFileSync } from 'node:fs'
import { createContext, Script } from 'node:vm'
import { hrtime } from 'node:process'

const [path, tape, roundsArg, warmupsArg] = process.argv.slice(2)
const rounds = Number(roundsArg)
const warmups = Number(warmupsArg)
const source = readFileSync(path, 'utf8')
const cachedData = new Script(source, { filename: path }).createCachedData()
const rows = readFileSync(tape, 'utf8').trim().split('\n').map(line => line.split(' ').map(Number))
if (!Number.isSafeInteger(rounds) || rounds < 1 || !Number.isSafeInteger(warmups) ||
    warmups < 0 || rows.length < rounds + warmups) {
  throw new Error('Expected at least one input per cold sample')
}

function open() {
  const realm = createContext()
  const script = new Script(source, { filename: path, cachedData })
  if (script.cachedDataRejected) throw new Error('V8 rejected the code cache')
  script.runInContext(realm)
  return realm
}

function checkState(realm) {
  if (realm.basketState() !== 231) throw new Error('Basket changed')
}

const samples = { coldNs: [], firstNs: [], coldPrices: [], hotNs: [], checksums: [] }
for (let i = 0; i < warmups + rounds; i++) {
  const row = rows[i]
  const start = hrtime.bigint()
  const realm = open()
  const ready = hrtime.bigint()
  const value = realm.quote(row[0], row[1], row[2])
  const end = hrtime.bigint()
  if (value !== row[3]) throw new Error(`Wrong cold price at ${i}`)
  checkState(realm)
  if (i >= warmups) {
    samples.coldNs.push(Number(end - start))
    samples.firstNs.push(Number(end - ready))
    samples.coldPrices.push(value)
  }
}

const realm = open()
const results = new Float64Array(rows.length)
for (let i = 0; i < warmups + rounds; i++) {
  const start = hrtime.bigint()
  for (let j = 0; j < rows.length; j++) {
    const row = rows[j]
    const value = realm.quote(row[0], row[1], row[2])
    if (typeof value !== 'number') throw new Error('Non-numeric quote')
    results[j] = value
  }
  const elapsed = hrtime.bigint() - start
  if (results.some((value, j) => value !== rows[j][3])) throw new Error(`Wrong hot prices in round ${i}`)
  checkState(realm)
  if (i >= warmups) {
    samples.hotNs.push(Number(elapsed))
    samples.checksums.push(results.reduce((sum, value) => sum + value, 0))
  }
}
console.log(JSON.stringify(samples))

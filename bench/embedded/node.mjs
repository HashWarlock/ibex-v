import { readFileSync } from 'node:fs'
import { createContext, runInContext } from 'node:vm'

function count(s, minimum) {
  const n = Number(s)
  if (!/^\d+$/.test(s) || n < minimum || n > 2147483647) {
    throw new Error(`Expected a decimal count from ${minimum} to 2147483647, got "${s}"`)
  }
  return n
}

if (process.argv.length !== 6) {
  throw new Error('Usage: node bench/embedded/node.mjs PATH ITERATIONS ROUNDS WARMUPS')
}
const path = process.argv[2]
const iterations = count(process.argv[3], 1)
const rounds = count(process.argv[4], 1)
const warmups = count(process.argv[5], 0)
const context = createContext()
runInContext(readFileSync(path, 'utf8'), context, { filename: path })
const quote = runInContext('quote', context)
const elapsedNs = []
const checksums = []

for (let round = -warmups; round < rounds; round++) {
  let sum = 0
  const start = process.hrtime.bigint()
  for (let i = 0; i < iterations; i++) {
    const value = quote()
    if (typeof value !== 'number') throw new Error('quote() must return a number')
    sum += value
  }
  const elapsed = process.hrtime.bigint() - start
  if (!Number.isSafeInteger(sum)) throw new Error('Expected a safe integer checksum')
  if (round >= 0) {
    elapsedNs.push(Number(elapsed))
    checksums.push(sum)
  }
}
console.log(JSON.stringify({ elapsedNs, checksums }))

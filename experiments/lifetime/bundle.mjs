// Build an isolated, disarmed test copy outside the game's watched directories.
import { readFileSync, writeFileSync } from 'node:fs'
import { resolve } from 'node:path'
const [mode, file] = process.argv.slice(2)
if (!['observe','pair','owner','witness-A','witness-B'].includes(mode) || !file)
  throw Error('Expected observe, pair, owner, witness-A or witness-B and a new output path')
const read = name => readFileSync(resolve(import.meta.dirname, name + '.luau'), 'utf8')
let body
if (mode === 'observe') body = read('observe')
else if (mode.startsWith('witness-')) body = read('witness').replace('local label="A"', 'local label="' + mode.at(-1) + '"')
else {
  body = read('../live_ownership').replace('local lifetime = nil', 'local lifetime = Generation.new(vise.events)')
  if (mode === 'owner') body = body.replace('local publish = false', 'local publish = true')
  if (mode === 'pair') body = body.replace('local pair = false', 'local pair = true')
  for (const required of ['local armed = false', 'local lifetime = Generation.new(vise.events)',
    mode === 'pair' ? 'local pair = true' : 'local publish = true']) {
    if (!body.includes(required)) throw Error('Unexpected probe source')
  }
}
writeFileSync(file,'local Generation=(function()\n'+read('generation')+'\nend)()\n'+body,{flag:'wx'})

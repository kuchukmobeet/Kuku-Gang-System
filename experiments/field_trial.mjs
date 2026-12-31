// Stage one of the bounded field diagnostics under a temporary name.
// Never replace an installed file. The process must stay alive until cleanup.
import { lstatSync, readFileSync, writeFileSync, unlinkSync, linkSync, realpathSync } from 'node:fs'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'
import { randomUUID } from 'node:crypto'
import { setTimeout as delay } from 'node:timers/promises'
import { placementBundle } from './placement_bundle.mjs'

const limits = new Map([
  ['pause_gap', 100], ['walk_observe', 65], ['outfit_observe', 20],
  ['outfit_cancel', 15], ['placement_observe', 12],
])

export async function fieldTrial(folder, name, wait = delay) {
  const seconds = limits.get(name)
  if (!seconds) throw Error('Unknown field diagnostic')
  const directory = realpathSync(folder)
  const file = join(directory, 'kuku_trial_' + name + '.luau')
  const staging = join(directory, '.kuku-' + randomUUID() + '.tmp')
  const data = name === 'placement_observe' ? Buffer.from(placementBundle())
    : readFileSync(join(import.meta.dirname, name + '.luau'))
  // Make the whole file visible in a single operation with exclusive creation.
  writeFileSync(staging, data, { flag: 'wx' })
  const original = lstatSync(staging, { bigint: true })
  try {
    linkSync(staging, file)
  } finally {
    unlinkSync(staging)
  }
  const controller = new AbortController()
  const stop = () => controller.abort()
  const signals = ['SIGINT', 'SIGTERM', 'SIGHUP']
  for (const signal of signals) process.once(signal, stop)
  try {
    await wait(seconds * 1000, undefined, { signal: controller.signal })
  } catch (e) {
    if (e.name !== 'AbortError' || !controller.signal.aborted) throw e
  } finally {
    for (const signal of signals) process.off(signal, stop)
    const current = lstatSync(file, { bigint: true, throwIfNoEntry: false })
    if (current) {
      if (!current.isFile() || current.ino !== original.ino || current.dev !== original.dev ||
          !readFileSync(file).equals(data)) throw Error('Diagnostic changed. Left in place: ' + file)
      unlinkSync(file)
    }
  }
}

if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
  if (process.argv.length !== 4) throw Error('Expected scripts directory and diagnostic name')
  await fieldTrial(process.argv[2], process.argv[3])
  console.log('Temporary diagnostic removed. Verify results in the current VISE log.')
}

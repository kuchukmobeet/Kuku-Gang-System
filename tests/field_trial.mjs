import { mkdtempSync, readdirSync, readFileSync, writeFileSync, rmSync, renameSync } from 'node:fs'
import { join } from 'node:path'
import { tmpdir } from 'node:os'
import assert from 'node:assert/strict'
import { fieldTrial } from '../experiments/field_trial.mjs'

export async function trialChecks() {
  const temp = mkdtempSync(join(tmpdir(), 'kuku-field-'))
  const file = join(temp, 'kuku_trial_pause_gap.luau')
  try {
    await assert.rejects(fieldTrial(temp, '../outside'), /Unknown/)
    await fieldTrial(temp, 'pause_gap', async ms => {
      assert.equal(ms, 100000)
      assert.match(readFileSync(file, 'utf8'), /KukuGap1/)
      await assert.rejects(fieldTrial(temp, 'pause_gap'), { code: 'EEXIST' })
    })
    assert.deepEqual(readdirSync(temp), [])
    await assert.rejects(fieldTrial(temp, 'placement_observe', async () => {
      assert.match(readFileSync(join(temp,'kuku_trial_placement_observe.luau'),'utf8'), /KukuSite1/)
      throw Error('interrupted')
    }), /interrupted/)
    assert.deepEqual(readdirSync(temp), [])
    await assert.rejects(fieldTrial(temp, 'pause_gap', async () => {
      const old = join(temp, 'previous')
      renameSync(file, old)
      writeFileSync(file, readFileSync(old))
    }), /changed/)
    assert.match(readFileSync(file,'utf8'), /KukuGap1/)
    renameSync(file, join(temp, 'replacement'))
    await assert.rejects(fieldTrial(temp, 'pause_gap', async () => {
      writeFileSync(file, 'edited')
    }), /changed/)
    assert.equal(readFileSync(file,'utf8'), 'edited')
  } finally {
    rmSync(temp, { recursive: true, force: true })
  }
  console.log('PASS field trial timeout, interruption, name collision, replacement and edit safeguards')
}

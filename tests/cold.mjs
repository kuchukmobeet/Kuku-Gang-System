import { spawnSync } from 'node:child_process'
import { appendFileSync, cpSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

export function cold({ root, demo, data, literal, check }) {
  const temp = mkdtempSync(join(tmpdir(), 'kuku-cold-'))
  try {
    const scripts = join(temp, 'scripts')
    const file = join(scripts, '.data', 'kuku.json')
    const pkg = join(temp, 'packages', 'kuku')
    const entry = join(pkg, 'scripts', 'main.luau')
    mkdirSync(scripts)
    cpSync(join(root, 'packages', 'kuku'), pkg, { recursive: true })
    cpSync(join(root,'experiments','tracked_peds.luau'),join(pkg,'scripts','lib','tracked_peds.luau'))
    appendFileSync(entry, '\nlocal HARBOR = ' + literal(data.originalFaction) + '\nlocal COURTYARD = ' +
      literal(data.originalTerritory) + '\nlocal PATCHES = ' + literal(data.patches) + '\n')
    appendFileSync(entry, 'local POLICY = ' + literal(data.policy) + '\nlocal ROUTINE = ' +
      literal(data.events.definition) + '\nlocal STANDARD = ' + literal(data.conflicts.conflictProfile) + '\n')
    appendFileSync(entry, readFileSync(join(root, 'tests', 'cold.luau'), 'utf8'))
    function boot(mode) {
      const run = spawnSync(demo, ['--watch', scripts], {
        cwd: temp, input: '\n'.repeat(20) + 'quit\n', encoding: 'utf8', timeout: 15000, windowsHide: true,
      })
      check('cold-exit', 0, run.status)
      const out = run.stdout + run.stderr
      check('host-errors', 0, (out.match(/\[(error|warning)\]/gi) || []).length)
      check('cold-' + mode, true, out.includes('COLD ' + mode))
      return out
    }
    const written = boot('written')
    check('stored-transition',true,written.includes('COLD reconciled'))
    const bytes = readFileSync(file)
    const json = JSON.parse(bytes)
    const a = json.kuku_world_1_A
    const b = json.kuku_world_1_B
    check('bank-a', 3, a.checkpointSeq)
    check('bank-b', 2, b.checkpointSeq)
    check('world-revision', b.worldRevision + 1, a.worldRevision)
    for (const bank of [a, b]) {
      check('decision', 0.866667, bank.pendingDecisions.custom_harbor.trace.score)
      check('random', 1, bank.pendingDecisions.custom_harbor.selection.version)
      check('conflict', 'offscreen', bank.conflictCursors.war.mode)
      check('running', 'running', bank.eventClaims.instances.event_0001.state)
      check('claims', 2, Object.keys(bank.eventClaims.seats).length)
      check('accepted', 'accepted', bank.receipts.request_0001.status)
    }
    check('count', 6, a.counters.member)
    const timings = Array.from(written.matchAll(/WRITE (\d+) ([\d.]+) (\d+) (\d+)/g), m => m.slice(1).map(Number))
    check('write-count', 3, timings.length)
    const loaded = boot('recovered')
    check('revision-match', true, loaded.includes('RECOVER ' + a.worldRevision + ' ' + a.clock.worldTimeMs))
    check('cold-unchanged', true, bytes.equals(readFileSync(file)))
    // Separate disposable store. Never clear the checkpoint fixture.
    const limits = join(temp, 'limits')
    mkdirSync(limits)
    writeFileSync(entry, readFileSync(join(root, 'tests', 'limits.luau')))
    const probe = spawnSync(demo, ['--watch', limits], {
      cwd: temp, input: '\n\nquit\n', encoding: 'utf8', timeout: 15000, windowsHide: true,
    })
    check('limit-probe', true, probe.stdout.includes('LIMITS verified'))
    check('file-cap', 65536, readFileSync(join(limits, '.data', 'kuku.json')).length)
    console.log('PASS VISE cold restart, ' + bytes.length + ' bytes, writes [sequence, ms, nodes, estimated bytes] ' + JSON.stringify(timings))
  } finally {
    rmSync(temp, { recursive: true, force: true })
  }
}

import { spawnSync } from 'node:child_process'
import { appendFileSync, cpSync, mkdirSync, mkdtempSync, readFileSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

export function soak({ root, demo, check }) {
  const temp = mkdtempSync(join(tmpdir(), 'kuku-soak-'))
  try {
    const scripts = join(temp, 'scripts')
    const pkg = join(temp, 'packages', 'kuku')
    mkdirSync(scripts)
    cpSync(join(root, 'packages', 'kuku'), pkg, { recursive: true })
    appendFileSync(join(pkg, 'scripts', 'main.luau'), '\n' + readFileSync(join(root, 'tests', 'soak.luau'), 'utf8'))
    const run = spawnSync(demo, ['--watch', scripts], {
      cwd: temp, input: '\n'.repeat(251) + 'quit\n', encoding: 'utf8', timeout: 30000, windowsHide: true,
    })
    check('soak-exit', 0, run.status)
    const out = run.stdout + run.stderr
    check('soak-errors', 0, (out.match(/\[(error|warning)\]/gi) || []).length)
    const values = out.match(/SOAK ([\d. ]+)/)?.[1].trim().split(' ').map(Number)
    check('metrics', 9, values?.length)
    check('callbacks', 240, values[0])
    check('transitions', 12, values[6])
    check('clock', true, values[3] > 0 && values[8] > 0)
    console.log('PASS soak [ticks, median/p95/max ms, queue age ms, retired, exits, peak saved nodes, max write ms] ' + JSON.stringify(values))
  } finally {
    rmSync(temp, { recursive: true, force: true })
  }
}

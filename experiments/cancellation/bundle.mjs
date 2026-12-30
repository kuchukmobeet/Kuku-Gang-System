// Standalone offline + in-game diagnostic. No runtime disk imports.
import { readFileSync, writeFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { pathToFileURL } from 'node:url'

export function cancellationBundle(pair = false, recovery = false) {
  const read = path => readFileSync(resolve(import.meta.dirname, path + '.luau'), 'utf8')
  const modules = ['records','sources','geometry','catalog','placement','ownership','tracked_peds','generation']
  const parts = ['local armed = false', 'if not armed then vise.log("[KukuCancel] disarmed") return end',
    'local pair = ' + pair, 'local libs={}']
  for (const name of modules) {
    const path = name === 'tracked_peds' ? '../tracked_peds' : name === 'generation' ? '../lifetime/generation'
      : '../../packages/kuku/scripts/lib/' + name
    const src = read(path).replace(/require\("@\/(\w+)"\)/g, 'libs.$1')
    if (/\brequire\s*\(/.test(src)) throw Error('Unbundled dependency in ' + path)
    parts.push('libs.' + name + '=(function()',src,'end)()')
  }
  const shared = read('../live_ownership').match(/^local api=vise\.native.*?(?=^local state,age)/ms)?.[0]
  if (!shared?.includes('local function site(') || shared.includes('vise.on_tick')) throw Error('Site helper changed')
  const dual = recovery === 'dual'
  if (dual && pair) throw Error('The keeper supports one reservation per run')
  if (dual) parts.push('libs.keeper=(function()',read('../recovery/keeper'),'end)()')
  const tag = dual ? '[KukuKeeper]' : recovery ? '[KukuRecovery]' : '[KukuCancel]'
  parts.push(shared.replace('[KukuOwner]',tag),
    recovery && !dual ? read('../recovery/supervisor') : 'local supervisor=nil', read('run'))
  return parts.join('\n')
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [mode, dest] = process.argv.slice(2)
  if (!['single','pair'].includes(mode) || !dest) throw Error('Expected single or pair and a new output file')
  writeFileSync(dest, cancellationBundle(mode==='pair'), {flag:'wx'})
}

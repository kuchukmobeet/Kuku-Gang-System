// Standalone offline + in-game diagnostic. No runtime disk imports.
import { readFileSync, writeFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { pathToFileURL } from 'node:url'

export function cancellationBundle(pair = false, recovery = false, trial = null) {
  const read = path => readFileSync(resolve(import.meta.dirname, path + '.luau'), 'utf8')
  const modules = ['records','sources','geometry','catalog','placement','ownership','transition','tracked_peds','generation']
  if (['social','schedule','blocked','prop','fixture'].includes(trial)) modules.push('fixtures','activities')
  if (trial==='prop') modules.push('factions','territories','profiles','members','conflicts',
    'appearance','field','proprequests','wardrobe')
  if (trial==='blocked') modules.push('routines')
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
  if (trial) {
    if (recovery || !['look','retry','health','site','route','wander','social','schedule','blocked','prop','fixture'].includes(trial)
        || pair !== ['site','social'].includes(trial)) throw Error('Invalid field trial')
    const body=read(trial==='fixture' ? '../fixture_trial' : trial==='prop' ? '../prop_trial' : '../member_trial')
    parts.push('libs.trial=(function(mode)\n'+body+'\nend)("'+trial+'")')
  }
  const tag = trial ? '[KukuMember]' : dual ? '[KukuKeeper]' : recovery ? '[KukuRecovery]' : '[KukuCancel]'
  parts.push(shared.replace('[KukuOwner]',tag),
    recovery && !dual ? read('../recovery/supervisor') : 'local supervisor=nil', read('run'))
  return parts.join('\n')
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [mode, dest] = process.argv.slice(2)
  if (!mode || !dest) throw Error('Expected mode and a new output file')
  const trial = ['single','pair'].includes(mode) ? null : mode
  writeFileSync(dest, cancellationBundle(['pair','site','social'].includes(mode),false,trial), {flag:'wx'})
}

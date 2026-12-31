// Assemble the actual placement implementation into one standalone test script.
import {readFileSync, writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {pathToFileURL} from 'node:url'

export function placementBundle() {
  const parts = ['local modules = {}']
  for (const key of ['records','sources','geometry','catalog','placement']) {
    const source = readFileSync(resolve(import.meta.dirname,'../packages/kuku/scripts/lib',key+'.luau'),'utf8')
    const local = source.replace(/require\("@\/(\w+)"\)/g,'modules.$1')
    if (local.includes('require(')) throw Error('Unexpected dependency in '+key)
    parts.push('modules.'+key+' = (function()\n'+local+'\nend)()')
  }
  parts.push(readFileSync(resolve(import.meta.dirname,'placement_observe.luau'),'utf8'))
  return parts.join('\n')
}

if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
  if (!process.argv[2]) throw Error('Expected a fresh destination')
  writeFileSync(process.argv[2],placementBundle(),{flag:'wx'})
}

import { readFileSync, writeFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import { cancellationBundle } from '../cancellation/bundle.mjs'

export function recoveryBundle(role, mode, run) {
  const roles = mode==='dual' ? ['keeper','issuer','supervisor'] : ['supervisor','owner','replacement']
  if (!['pending','timed','ready','active','stopped','dual'].includes(mode) ||
      !roles.includes(role) || typeof run!=='string' || !/^[a-z0-9]{8,24}$/.test(run)) {
    throw Error('Expected role, mode and unique 8–24 character lowercase run label')
  }
  const config = 'local mode="' + mode + '"\nlocal channel="kuku.recovery.' + run + '."\n'
  const read = name => readFileSync(resolve(import.meta.dirname,name+'.luau'),'utf8')
  if (mode==='dual') {
    if (role==='keeper') return config + cancellationBundle(false,'dual')
    return config + 'local Keeper=(function()\n' + read('keeper') + '\nend)()\n' +
      'Keeper.client(vise,channel.."' + role + '")\n'
  }
  if (role === 'supervisor') return config + cancellationBundle(false,true)
  if (role === 'replacement') return config + read(role)
  return config + 'local armed = false\nif not armed then return end\n' + read(role)
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [role,mode,run,file] = process.argv.slice(2)
  writeFileSync(file, recoveryBundle(role,mode,run), {flag:'wx'})
}

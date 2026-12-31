import { spawn } from 'node:child_process'
import { mkdirSync, mkdtempSync, readFileSync, rmSync, unlinkSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { once } from 'node:events'

// Advance only after VISE has acknowledged the previous input. A fixed sleep
// can change the files before the original clients have even been registered.
export async function keeperWatch({root, demo, check}) {
  for (const mode of ['remove', 'reload']) {
    const temp = mkdtempSync(join(tmpdir(), 'kuku-watch-'))
    const scripts = join(temp, 'scripts')
    const lib = join(scripts, 'lib')
    let host, closed
    try {
      mkdirSync(lib, {recursive:true})
      for (const name of ['records','sources','geometry','catalog','placement','ownership','transition',
        'experiments/tracked_peds','experiments/recovery/keeper','tests/tracked_fake']) {
        const source = name.includes('/') ? name : 'packages/kuku/scripts/lib/' + name
        const code = readFileSync(join(root, source + '.luau'), 'utf8').replaceAll('require("@/', 'require("')
        writeFileSync(join(lib, name.split('/').at(-1) + '.luau'), code)
      }
      const clients = ['issuer','supervisor'].map(role => {
        const file = join(scripts, role + '.luau')
        const code = 'require("keeper").client(vise,"kuku.test.' + role + '")\n' +
          'vise.on_unload(function(reason) vise.log("CLIENT ' + role + ' "..reason) end)\n'
        writeFileSync(file, code)
        return {file, code}
      })
      writeFileSync(join(scripts,'watcher.luau'), 'local scenario="' + mode + '"\n' +
        readFileSync(join(root,'tests','keeper_watch.luau'),'utf8'))
      host = spawn(demo, ['--watch',scripts], {cwd:temp, windowsHide:true, timeout:15000})
      closed = once(host,'close')
      let output = '', changed = false, quit = false
      host.stderr.on('data', data => { output += data })
      host.stdin.on('error', () => {}) // Unexpected termination fails the exit and marker checks below.
      let pending = ''
      for await (const chunk of host.stdout) {
        output += chunk
        pending += chunk
        if (!pending.includes('watch>') || quit) continue
        pending = ''
        if (!changed && output.includes('KEEPER armed ')) {
          for (const {file,code} of clients) {
            if (mode==='remove') unlinkSync(file)
            else writeFileSync(file, code + '-- replacement VM\n')
          }
          changed = true
        }
        quit = output.includes('KEEPER drained ') || /\[error\]/i.test(output) || output.length>16000
        host.stdin.write(quit ? 'quit\n' : '\n')
      }
      const [status] = await closed
      check('watch-exit', 0, status)
      check('watch-errors', 0, (output.match(/\[(error|warning)\]/gi) || []).length)
      check('watch-issued', 1, (output.match(/KEEPER armed /g) || []).length)
      for (const role of ['issuer','supervisor']) {
        check('unload-'+role,true,output.includes('CLIENT '+role+' '+(mode==='remove'?'removed':'reload')))
      }
      const loss = mode==='remove' ? 'missing/missing' : 'unclaimed/unclaimed'
      check('watch-drained', true, output.includes('KEEPER drained ' + loss))
      console.log('PASS VISE offline dual client ' + mode + ', ' + loss + ', simulated NPC retired once')
    } finally {
      if (host && host.exitCode===null && host.signalCode===null) host.kill()
      if (closed) await closed.catch(() => {})
      rmSync(temp,{recursive:true,force:true,maxRetries:3})
    }
  }
}

import { spawnSync } from 'node:child_process'
import { appendFileSync, cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { extract, readParts, rejectionTests, revision } from './fixtures.mjs'
import { cold } from './cold.mjs'
import { soak } from './soak.mjs'
import { cancellationBundle } from '../experiments/cancellation/bundle.mjs'
import { recoveryBundle } from '../experiments/recovery/bundle.mjs'
import { keeperWatch } from './keeper_watch.mjs'
import { placementBundle } from '../experiments/placement_bundle.mjs'
import { trialChecks } from './field_trial.mjs'

const root = resolve(import.meta.dirname, '..')
const sdk = process.env.VISE_SDK || join(root, '..', 'vise sdk', 'VISE-Offline-Luau-0.1.0-windows-x64')
const demo = join(sdk, 'bin', 'vise-offline-demo.exe')
const seed = 42
const cases = ['loader', 'capabilities', 'menu', 'adapter', 'transactions', 'clock', 'streams', 'replay', 'outcomes',
  'catalog', 'validation', 'sampling', 'harbor', 'copies', 'drafts', 'refresh', 'replacement',
  'wardrobe', 'attachments', 'atomicity', 'territory', 'geometry', 'activation',
  'overlap', 'placement', 'capacity', 'probes', 'shortfall',
  'movement', 'social', 'schedules', 'objects', 'extensions', 'courtyard', 'territory-draft',
  'member-patch', 'profiles', 'recognition', 'composition',
  'population', 'resident-reload', 'claims', 'logical', 'transfer', 'history', 'pinned', 'migration',
  'health', 'attribute-failure', 'behavior', 'member-menu', 'ambiguous', 'approved-variation', 'population-batch',
  'encoding', 'decoding', 'storage-limits', 'package-budget',
  'banks', 'slot-switch', 'migration-copy', 'admission', 'claim-load', 'slot-members', 'coalesced',
  'handoff', 'capture', 'resolution', 'scheduling', 'abandon',
  'builder', 'admit-pair', 'finish-pair', 'preemption', 'linked', 'children', 'queue-order', 'failure-retry',
  'final-seat', 'physical-confirm', 'utility', 'knowledge', 'policy-harbor', 'policy-finish', 'feedback',
  'preferences', 'rotation', 'autonomous', 'choice-reload',
  'ownership', 'quarantine',
  'samples', 'editor-start', 'editor-preview', 'editor-roster', 'editor-restore', 'editor-events', 'editor-result',
  'editor-geometry', 'editor-invalid', 'editor-profiles', 'editor-offline', 'editor-reload', 'editor-conflict', 'editor-create',
  'editor-capacity','editor-global','editor-dispatch',
  'deferred-replay', 'suspend-replay', 'handoff-replay', 'third-party', 'overlap-owner', 'route-invalid', 'scale-limit',
  'corrupt-active', 'corrupt-policy', 'tracked-pair', 'tracked-submission', 'tracked-late',
  'tracked-proof', 'tracked-identity', 'tracked-host-loss', 'tracked-probe', 'live-probe-guard', 'pair-probe', 'stream-probe',
  'generation-reader', 'generation-probe', 'cancel-drain', 'cancel-uncertain', 'cancel-bundle', 'recovery-bundle', 'recovery-guard',
  'dual-loss', 'dual-bundle', 'transition-in-flight', 'save-reentry',
  ...['success','no-reader','duplicate','hash','no-model','foreign','swapped','stale','unknown','timeout','late',
      'player-change','old-reader'].flatMap(k=>['prop-warmup-'+k,'prop-trial-'+k]),
  ...['unknown','timeout','late'].flatMap(k=>Array.from({length:9},(_,i)=>'prop-trial-'+k+'-'+(i+1))),
  'manual-fence', 'boundary-shared-ledger', 'boundary-during-write', 'boundary-rearm',
  ...['pending','held','active','cancelling','retiring','confirming'].map(k=>'world-fence-'+k),
  ...['missing','other-process','other-origin','other-successor','entities','requests',
    'dirty','unreadable','changed','nested','wrong-story','rollback','process','race'].map(k=>'boundary-'+k),
  ...['save','stale','missing','reading','regression'].map(k=>'signal-'+k),
  'pause-independent', 'menu-reader', 'prop-capabilities', 'prop-duplicate', 'prop-replaced',
  'object-lifetime', 'outfit-request-mismatch',
  ...['life','cancel','failed','refused','stale','release','parent','replacement','world',
      'close','collision','duplicate','model','ambiguous','mid-attach','cleanup-world','cleanup-alias'].map(k=>'async-prop-'+k),
  'save-war-begin','save-war-stage','save-war-recover','save-war-return','save-war-rollback',
  'field-samples', 'outfit-confirm', 'outfit-cancel', 'outfit-cleanup', 'prop-retire', 'attribute-readback',
  'field-close', 'field-counts', 'route-progress', 'route-blocked', 'social-pair', 'object-loss', 'wander-schedule',
  'field-return', 'pause-resume', 'outfit-inventory', 'probe-field', 'probe-outfit', 'probe-retry',
  'daily-patrol', 'daily-social', 'daily-fallback', 'daily-opportunity', 'daily-shutdown', 'daily-routes',
  ...['authoring','evidence','fallback','completed','late','race','replacement','foreign','readback',
      'duplicate','alias','vacated','no-adapter','solo','checkpoint'].map(k=>'fixture-'+k),
  'return-fence', 'return-clamp', 'return-interrupt', 'daily-exhausted', 'daily-weight']
const read = file => readFileSync(file, 'utf8')
function reviewPackage() {
  const dir = join(root, 'packages', 'kuku')
  const files = readdirSync(dir, { recursive: true, withFileTypes: true })
  for (const entry of files) {
    const file = join(entry.parentPath, entry.name)
    const name = file.slice(dir.length + 1).replaceAll('\\', '/')
    if (entry.isDirectory()) {
      check('package-directory', true, ['scripts', 'scripts/lib'].includes(name))
      continue
    }
    check('source-only', true, entry.isFile() && /^(vise\.mod\.json|scripts\/main\.luau|scripts\/lib\/[a-z]+\.luau)$/.test(name))
    const text = read(file)
    check('private-paths', false, /[A-Za-z]:[\\/]|\/Users\/|\/home\/|\.ssh[\\/]/i.test(text))
    check('credentials', false, /github_pat_|gh[pousr]_[a-z0-9]{20,}|BEGIN [A-Z ]*PRIVATE KEY|bearer\s+[a-z0-9._-]{20,}/i.test(text))
    check('entity-dispatch', false, /vise\.native|_CREATE_PED|spawn_async/.test(text))
  }
}
let fixture = 'unread'
let scenario = 'fixtures'
let failure
let assertions = 0

// Never relay host output, stack traces, arbitrary strings or environment values.
function safe(value) {
  if (typeof value === 'boolean' || typeof value === 'number') return value
  if (typeof value === 'string' && /^(true|false|nil|-?\d+(\.\d+)?|[a-z][a-z0-9-]{0,31})$/.test(value)) return value
  return typeof value
}

function check(label, expected, observed) {
  assertions++
  if (expected === observed) return
  failure = { scenario, check: label, expected: safe(expected), observed: safe(observed) }
  throw new Error('failed')
}

// Encode JSON as plain Luau data. Escape every string byte, including keys.
function literal(value) {
  if (typeof value === 'string') {
    return '"' + Array.from(Buffer.from(value), byte => '\\' + String(byte).padStart(3, '0')).join('') + '"'
  }
  if (Array.isArray(value)) return '{' + value.map(literal).join(',') + '}'
  if (value && typeof value === 'object') {
    return '{' + Object.entries(value).map(([k, v]) => '[' + literal(k) + ']=' + literal(v)).join(',') + '}'
  }
  if (typeof value === 'boolean' || Number.isFinite(value)) return String(value)
  throw new Error('invalid fixture value')
}

function session(data, instrument) {
  const temp = mkdtempSync(join(tmpdir(), 'kuku-'))
  try {
    const scripts = join(temp, 'scripts')
    const pkg = join(temp, 'packages', 'kuku')
    const lib = join(pkg, 'scripts', 'lib')
    const entry = join(pkg, 'scripts', 'main.luau')
    mkdirSync(scripts)
    cpSync(join(root, 'packages', 'kuku'), pkg, { recursive: true })
    const modules = readdirSync(lib).filter(name => name.endsWith('.luau'))
    if (instrument) {
      // The VISE console limits each script to 16 log lines on load.
      writeFileSync(join(lib, 'load_counts.luau'), 'local counts = {} \nreturn function(name) if name then counts[name] = (counts[name] or 0) + 1 end return counts end\n')
      for (const name of modules) {
        const file = join(lib, name)
        writeFileSync(file, 'require("@/load_counts")("' + name + '")\n' + read(file))
      }
      cpSync(join(root, 'tests', 'fake.luau'), join(lib, 'fake.luau'))
      // Exercise the experimental transport only in disposable, instrumented VMs.
      cpSync(join(root, 'experiments', 'tracked_peds.luau'), join(lib, 'tracked_peds.luau'))
      cpSync(join(root, 'experiments', 'recovery', 'keeper.luau'), join(lib, 'keeper.luau'))
      cpSync(join(root, 'tests', 'tracked_fake.luau'), join(lib, 'tracked_fake.luau'))
      cpSync(join(root,'tests','transition.luau'),join(lib,'transition_tests.luau'))
      const probe = read(join(root, 'experiments', 'tracked_capabilities.luau'))
      appendFileSync(entry, '\nlocal function runTrackedProbe(vise)\n' + probe + '\nend\n')
      cpSync(join(root, 'experiments', 'lifetime', 'generation.luau'), join(lib, 'generation.luau'))
      cpSync(join(root,'experiments','pause','reader.luau'),join(lib,'pause_reader.luau'))
      // Keep scenario bodies in their own modules under VISE's per-source limit.
      cpSync(join(root, 'tests', 'daily.luau'), join(lib, 'daily_tests.luau'))
      cpSync(join(root, 'tests', 'proprequests.luau'), join(lib, 'prop_tests.luau'))
      for (const name of ['pause_gap','walk_observe','outfit_observe','outfit_cancel','placement_observe','prop_capabilities']) {
        const source = name === 'placement_observe' ? placementBundle() : read(join(root,'experiments',name+'.luau'))
        writeFileSync(join(lib,'probe_'+name+'.luau'), 'return function(vise)\n'+source+'\nend\n')
      }
      writeFileSync(join(lib,'field_tests.luau'),
        'return function(test,equal,harness,a,b,populated,mutable,PATCHES,uniformPool,customized,' +
        'site,route,aligned,windows,HARBOR,ground,startWar,war,operation,monitor,memoryStore)\n' +
        read(join(root,'tests','field.luau')) + '\n' + read(join(root,'tests','probe_field.luau')) + '\nend\n')
      const ownership = read(join(root, 'experiments', 'live_ownership.luau'))
      const assembled = cancellationBundle().replace('local armed = false','').replace('local pair = false','')
      const prop = cancellationBundle(false,false,'prop')
      check('prop-disarmed',true,prop.startsWith('local armed = false'))
      check('prop-source-limit',true,Buffer.byteLength(prop)<262144)
      check('prop-bounded',false,/GET_CLOSEST_OBJECT|SCENARIO_POINT|\.world\.objects|\brequire\s*\(/.test(prop))
      writeFileSync(join(lib,'prop_bundle.luau'),'return function(vise,armed)\n'+prop.replace('local armed = false','')+'\nend\n')
      cpSync(join(root,'tests','prop_trial.luau'),join(lib,'prop_trial_test.luau'))
      const fixture = cancellationBundle(false,false,'fixture')
      check('fixture-disarmed',true,fixture.startsWith('local armed = false'))
      check('fixture-source-limit',true,Buffer.byteLength(fixture)<262144)
      check('fixture-bounded',false,/GET_CLOSEST_OBJECT|SCENARIO_POINT|\.world\.objects|OBJECT::|CREATE_OBJECT|SET_ENTITY_|\brequire\s*\(/.test(fixture))
      writeFileSync(join(lib,'fixture_bundle.luau'),'return function(vise,armed)\n'+fixture.replace('local armed = false','')+'\nend\n')
      cpSync(join(root,'tests','fixture_trial.luau'),join(lib,'fixture_trial_test.luau'))
      for (const mode of ['look','retry','health','site','social','route','wander','schedule','blocked']) {
        const pair = ['site','social'].includes(mode)
        const src = cancellationBundle(pair,false,mode)
        check('disarmed-'+mode,true,src.startsWith('local armed = false'))
        check('self-contained-'+mode,false,/\brequire\s*\(/.test(src))
        writeFileSync(join(lib,'member_'+mode+'.luau'),'return function(vise)\n'+src+'\nend\n')
        appendFileSync(entry,'\ndo local message\nrequire("@/member_'+mode+'")({log=function(s) message=s end})\n'+
          'assert(message=="[KukuCancel] disarmed") end\n')
      }
      for (const role of ['supervisor','owner','replacement']) {
        const bundle = recoveryBundle(role,'pending','offline01')
        check('recovery-disarmed',false,bundle.includes('local armed = true'))
        const src = bundle.replace('local armed = false','').replace('local mode="pending"','')
        writeFileSync(join(lib,'recovery_'+role+'.luau'), 'return function(vise,armed,mode)\n'+src+'\nend\n')
        appendFileSync(entry, '\nlocal recovery_'+role+'=require("@/recovery_'+role+'")\n')
      }
      writeFileSync(join(lib,'cancel_test.luau'),'return function(vise,armed,pair)\n'+assembled+'\nend\n')
      appendFileSync(entry, '\nlocal runCancellation=require("@/cancel_test")\n')
      for (const role of ['keeper','issuer','supervisor']) {
        const bundle = recoveryBundle(role,'dual','offline02')
        if (role==='keeper') check('keeper-disarmed',true,bundle.includes('local armed = false'))
        else check('client-no-dispatch',false,bundle.includes('vise.native'))
        writeFileSync(join(lib,'dual_'+role+'.luau'),'return function(vise,armed)\n'+
          bundle.replace('local armed = false','')+'\nend\n')
        appendFileSync(entry,'\nlocal dual_'+role+'=require("@/dual_'+role+'")\n')
      }
      check('probe-disarmed', true, ownership.includes('local armed = false'))
      const witness = read(join(root, 'experiments', 'lifetime', 'witness.luau'))
      appendFileSync(entry, '\nlocal function runWitness(vise, Generation)\n' + witness + '\nend\n')
      appendFileSync(entry, '\nlocal function runOwnershipProbe(vise, armed, pair, lifetime, publish)\n' +
        ownership.replace('local armed = false', '').replace('local pair = false', '')
          .replace('local lifetime = nil', '').replace('local publish = false', '') + '\nend\n')
      const stream = read(join(root, 'experiments', 'capability_probe.luau'))
      appendFileSync(entry, '\nlocal function runStreamProbe(vise, require)\n' + stream + '\nend\n')
      const bindings = {
        SEED: seed, FACTION: data.faction.id, AREA: data.territory.id,
        FACTION_REV: data.faction.revision, AREA_REV: data.territory.revision,
        POPULATION: data.territory.population.target,
      }
      for (const [key, value] of Object.entries(bindings)) {
        check('literal-' + key, true, typeof value === 'string' ? /^[\w-]+$/.test(value) : Number.isSafeInteger(value))
        appendFileSync(entry, '\nlocal ' + key + ' = ' + JSON.stringify(value))
      }
      const scenarios = ['phase02', 'phase03', 'phase04', 'phase05', 'phase06', 'phase07', 'phase08', 'phase09', 'phase10', 'phase11']
        .map(name => read(join(root, 'tests', name + '.luau'))).join('\n')
      appendFileSync(entry, '\nlocal POLICY = ' + literal(data.policy) + '\n')
      appendFileSync(entry, '\nlocal ROUTINE = ' + literal(data.events) + '\n')
      appendFileSync(entry, '\nlocal STANDARD = ' + literal(data.conflicts.conflictProfile) + '\n')
      appendFileSync(entry, '\nlocal HARBOR = ' + literal(data.originalFaction) + '\n')
      appendFileSync(entry, 'local COURTYARD = ' + literal(data.originalTerritory) + '\n')
      appendFileSync(entry, 'local PATCHES = ' + literal(data.patches) + '\n')
      appendFileSync(entry, 'local MODULES = ' + literal(modules) + '\n')
      appendFileSync(entry, read(join(root, 'tests', 'suite.luau')).replace('-- Additional scenarios', () => scenarios))
    }
    const run = spawnSync(demo, ['--watch', scripts], {
      cwd: temp, input: '\n'.repeat(cases.length) + 'quit\n', encoding: 'utf8', timeout: 15000, windowsHide: true,
    })
    check('host-exit', 0, run.status)
    const output = run.stdout + '\n' + run.stderr
    const lines = [...output.matchAll(/\[Luau\] ([^\r\n]+)/g)].map(m => m[1])
    const count = marker => lines.filter(line => line === marker).length
    check('entry-ready', 1, count('kuku ready'))
    const hostErrors = (output.match(/^\[(error|warning)\]/gim) || []).length
    if (!instrument) {
      check('host-errors', 0, hostErrors)
      return
    }
    // Registration order differs from the manifest. Report the interrupted
    // scenario before looking for unrelated cases that never got a tick.
    const last = lines.findLast(line => line.startsWith('START '))?.slice(6)
    const order = cases.includes(last) && !count('PASS ' + last)
      ? [last, ...cases.filter(name => name !== last)] : cases
    for (const name of order) {
      scenario = name
      const error = lines.find(line => line.startsWith('FAIL ' + name + ' '))
      if (error) {
        const [, , key, expected, observed] = error.split(' ')
        check(key, expected, observed)
      }
      check('completed', 1, count('PASS ' + name))
    }
    const done = lines.filter(line => /^DONE \d+$/.test(line))
    check('complete-suite', 1, done.length)
    const scale = lines.find(line => /^SCALE \d+ \d+ \d+$/.test(line))
    check('scale-metrics', true, Boolean(scale))
    console.log('PASS extra faction/site pairs, nodes and estimated bytes before node limit ' + scale.slice(6))
    check('host-errors', 0, hostErrors)
    const traces = {}
    for (const key of ['snapshot', 'facts', 'streams', 'harbor', 'courtyard', 'residents']) {
      const prefix = 'TRACE ' + key + ' '
      const sizes = lines.filter(line => line.startsWith('SIZE ' + key + ' '))
      check('trace-' + key, 1, sizes.length)
      traces[key] = lines.filter(line => line.startsWith(prefix)).map(line => line.slice(prefix.length)).join('')
      check('complete-' + key, Number(sizes[0].split(' ')[2]), Buffer.byteLength(traces[key]))
    }
    console.log('PASS ' + done[0].slice(5) + ' Luau assertions, ' + modules.length + ' module initializations, ' + cases.join(', '))
    return traces
  } finally {
    rmSync(temp, { recursive: true, force: true })
  }
}

try {
  const parts = readParts(root)
  fixture = revision(parts)
  const data = extract(parts, check)
  rejectionTests(parts, check)
  console.log('PASS six fixtures, ' + data.byId.size + ' roots, two patches and five rejection cases. Revision ' + fixture + ', seed ' + seed)
  scenario = 'sdk'
  check('demo-present-set-VISE_SDK', true, existsSync(demo))
  scenario = 'smoke'
  reviewPackage()
  session(data, false)
  console.log('PASS unmodified VISE package')
  scenario = 'first-load'
  const first = session(data, true)
  scenario = 'second-load'
  const second = session(data, true)
  scenario = 'compare'
  for (const key of Object.keys(first)) check(key, true, first[key] === second[key])
  scenario = 'restart'
  cold({root, demo, data, literal, check})
  scenario = 'keeper-watch'
  await keeperWatch({root, demo, check})
  scenario = 'field-trial'
  await trialChecks()
  scenario = 'soak'
  soak({root, demo, check})
  console.log('PASS identical snapshots, facts, streams, Harbor selection, courtyard and residents across two fresh VMs. ' + assertions + ' runner assertions.')
} catch {
  console.error(JSON.stringify({ fixture, seed, scenario, expected: 'completed', observed: 'error', ...failure }))
  process.exitCode = 1
}

import { createHash } from 'node:crypto'
import { readFileSync, readdirSync } from 'node:fs'
import { join } from 'node:path'

export function readParts(root) {
  const dir = join(root, 'roadmap')
  return Array.from({ length: 6 }, (_, i) => {
    const matches = readdirSync(dir).filter(name => name.startsWith((i + 1) + '_') && name.endsWith('.md'))
    if (matches.length !== 1) return []
    const source = readFileSync(join(dir, matches[0]), 'utf8').replaceAll('\r\n', '\n')
    return Array.from(source.matchAll(/^([~]{3}|[\x60]{3})json[ \t]*\n([\s\S]*?)^\1[ \t]*$/gm), m => m[2])
  })
}

export function revision(parts) {
  return createHash('sha256').update(JSON.stringify(parts)).digest('hex').slice(0, 16)
}

export function extract(parts, check) {
  const [faction, territory, patches, conflicts, events, policy] = parts.map((blocks, i) => {
    check('blocks-' + (i + 1), 1, blocks.length)
    let data
    try { data = JSON.parse(blocks[0]) } catch { check('parse-' + (i + 1), true, false) }
    check('schema-' + (i + 1), 1, data?.schemaVersion)
    return data
  })
  const byId = new Map()
  function register(value, id = value?.id) {
    check('root-id', true, typeof id === 'string' && /^[\w-]{1,80}$/.test(id))
    check('duplicate-root', false, byId.has(id))
    byId.set(id, value)
  }
  register(faction)
  register(territory)
  for (const value of [...patches.npcPresets, ...patches.aiTypes]) register(value)
  register(conflicts.conflictProfile)
  register(events.definition)
  register(events.request, events.request.requestId)
  register(events.instance)
  register(policy)

  const originalFaction = structuredClone(faction)
  const originalTerritory = structuredClone(territory)
  function patch(target, update, destination, key) {
    check('patch-target', true, update.id === target.id)
    check('patch-revision', target.revision, update.expectedRevision)
    check('patch-list', true, Array.isArray(update[key]))
    destination[key] = update[key]
    target.revision++
  }
  patch(faction, patches.factionPatch, faction, 'memberTypes')
  patch(territory, patches.territoryPatch, territory.population, 'composition')
  check('faction-link', true, territory.factionId === faction.id)
  check('anchors', 2, territory.spawnAnchors.length)
  check('composition', territory.population.target, territory.population.composition.reduce((n, row) => n + row.count, 0))
  return { originalFaction, originalTerritory, faction, territory, patches, conflicts, events, policy, byId }
}

export function rejectionTests(parts, check) {
  function reject(reason, edit) {
    const altered = structuredClone(parts)
    edit(altered)
    let observed = 'accepted'
    try {
      extract(altered, (key, expected, actual) => {
        if (expected !== actual) throw new Error(key)
      })
    } catch (error) {
      observed = error.message
    }
    check('reject-' + reason, true, observed === reason)
  }
  reject('blocks-1', p => { p[0] = [] })
  reject('blocks-2', p => p[1].push(p[1][0]))
  reject('parse-4', p => { p[3] = ['{'] })
  reject('duplicate-root', p => {
    const policy = JSON.parse(p[5][0])
    policy.id = JSON.parse(p[0][0]).id
    p[5][0] = JSON.stringify(policy)
  })
  reject('patch-revision', p => {
    const patch = JSON.parse(p[2][0])
    patch.territoryPatch.expectedRevision++
    p[2][0] = JSON.stringify(patch)
  })
}

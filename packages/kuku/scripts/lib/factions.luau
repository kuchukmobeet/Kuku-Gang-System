local Catalog = require("@/catalog")
local Records = require("@/records")
local Sources = require("@/sources")
local Factions = {}

-- Design candidates only. The model keys describe intended silhouettes.
local function candidate(id, name, color, description, model)
    return assert(Catalog.compile({
        schemaVersion = 1, id = id, revision = 1, name = name, description = description, color = color,
        models = {{
            model = model, weight = 1, defaultLookId = "default", source = "Kuku concept", build = "1.0.2.1",
            looks = {{id = "default", kind = "model_default", weight = 1, source = "Kuku concept", build = "1.0.2.1"}},
        }},
    }))
end

Factions.builtins = table.freeze({
    tideworks = candidate("tideworks", "Tideworks", "#1D777E",
        "Teal dock jackets, pale work trousers and boots", "concept_dock_worker"),
    ember_lane = candidate("ember_lane", "Ember Lane", "#CC5626",
        "Orange racing vests, black denim and low shoes", "concept_racer"),
})

function Factions.find(state, id)
    local row = state.records[id]
    if row and row.kind == "faction" then return row.data end
    return Factions.builtins[id]
end

function Factions.command(view, action, id, options)
    local cmd = table.clone(options or {})
    cmd.action, cmd.id = action, id
    cmd.worldId, cmd.sessionId = view.worldId, view.sessionId
    cmd.expectedWorldRevision = view.worldRevision
    local def = Factions.find(view, id)
    cmd.expectedRevision = if def then def.revision else 0
    return cmd
end

local function definitionEdit(def, expected)
    return {kind = "faction", id = def.id, expectedRevision = expected, data = def}
end

local function save(cmd, old)
    local draft = cmd.draft
    if type(draft) ~= "table" or draft.id ~= cmd.id then return nil, "wrong-draft" end
    if draft.revision ~= (if old then old.revision else 1) then return nil, "stale-draft" end
    local input = table.clone(draft)
    input.revision = cmd.expectedRevision + 1
    local def, reason = Catalog.compile(input)
    if not def then return nil, reason end
    return {definitionEdit(def, cmd.expectedRevision)}
end

function Factions.member(state, id)
    if not Catalog.id(id) or #id > 69 then return nil end
    return state.records["appearance_" .. id]
end

function Factions.appearanceEdit(id, desired, old)
    local revision = if old then old.revision else 0
    return {
        kind = "appearance", id = "appearance_" .. id, expectedRevision = revision,
        refs = table.freeze({desired.factionId}),
        data = table.freeze({memberId = id, desired = desired, generation = revision + 1}),
    }
end

local function memberChanges(base, cmd, def, streams)
    if not Records.list(cmd.members) or #cmd.members == 0 then return nil, "empty-selection" end
    local edits = {}
    for _, memberId in ipairs(cmd.members) do
        if not Catalog.id(memberId) or #memberId > 69 then return nil, "invalid-member" end
        if base.records[memberId] and base.records[memberId].kind == "resident" then return nil, "managed-member" end
        local row = Factions.member(base, memberId)
        if row and row.kind ~= "appearance" then return nil, "occupied-member" end
        if cmd.action == "assign" then
            if row then return nil, "already-assigned" end
        elseif not row or row.data.desired.factionId ~= def.id then
            return nil, "wrong-member"
        end
        local choice, result
        if cmd.action == "refresh" then
            local prior = row.data.desired
            choice, result = Catalog.resolve(def, prior.model, prior.lookId)
        else
            choice, result = Catalog.select(def, streams.appearance)
            if choice then streams.appearance = result end
        end
        if not choice then return nil, result end
        table.insert(edits, Factions.appearanceEdit(memberId, choice, row))
    end
    return edits
end

local function remove(base, cmd, def)
    local replacement = Factions.find(base, cmd.replacementId)
    if cmd.replacementId ~= nil and (not replacement or replacement.id == def.id) then
        return nil, "invalid-replacement"
    end
    local edits, dependents = {}, {}
    for id, row in pairs(base.records) do
        if table.find(row.refs, def.id) then table.insert(dependents, id) end
    end
    table.sort(dependents)
    for _, id in ipairs(dependents) do
        local row = base.records[id]
        if not replacement then return nil, "in-use" end
        -- Other domains must provide their own typed migration before removal.
        if row.kind ~= "appearance" then return nil, "unsupported-reference" end
        local prior = row.data.desired
        local choice, reason = Catalog.resolve(replacement, prior.model, prior.lookId)
        if not choice then return nil, reason end
        table.insert(edits, Factions.appearanceEdit(row.data.memberId, choice, row))
    end
    table.insert(edits, {kind = "faction", id = def.id, expectedRevision = def.revision, remove = true, data = def})
    return edits
end

-- Only the coordinator supplies writable copies of counters and streams.
function Factions.plan(base, cmd, counters, streams)
    if not Catalog.id(cmd.id) then return nil, "invalid-identity" end
    local def = Factions.find(base, cmd.id)
    if cmd.expectedRevision ~= (if def then def.revision else 0) then return nil, "stale-record" end
    if cmd.action == "save" then
        if Factions.builtins[cmd.id] then return nil, "read-only" end
        return save(cmd, def)
    end
    if not def then return nil, "missing-faction" end
    if cmd.action == "duplicate" then
        local copy = table.clone(def)
        repeat
            copy.id = Sources.allocate(counters, base.records, "faction")
            if not copy.id then return nil, "id-limit" end
        until not base.retired[copy.id] and not Factions.builtins[copy.id]
        copy.revision = 1
        copy.name = cmd.name or (def.name .. " copy")
        local compiled, reason = Catalog.compile(copy)
        if not compiled then return nil, reason end
        return {definitionEdit(compiled, 0)}
    end
    if cmd.action == "assign" or cmd.action == "refresh" or cmd.action == "reroll" then
        return memberChanges(base, cmd, def, streams)
    end
    if Factions.builtins[def.id] then return nil, "read-only" end
    if cmd.action == "rename" then
        local input = table.clone(def)
        input.name, input.revision = cmd.name, def.revision + 1
        local compiled, reason = Catalog.compile(input)
        if not compiled then return nil, reason end
        return {definitionEdit(compiled, def.revision)}
    end
    if cmd.action == "delete" then return remove(base, cmd, def) end
    return nil, "unknown-action"
end

return table.freeze(Factions)

local Catalog = require("@/catalog")
local Records = require("@/records")
local Factions = require("@/factions")
local Territories = require("@/territories")
local Profiles = {}

local function named(row)
    return type(row) == "table" and Catalog.id(row.id) and #row.id <= 70
        and type(row.name) == "string" and row.name:find("%S") ~= nil
end

local function uniqueIds(list, first)
    if not Records.list(list) then return false end
    local seen = {}
    if first then seen[first] = true end
    for _, id in ipairs(list) do
        if not Catalog.id(id) or seen[id] then return false end
        seen[id] = true
    end
    return true
end

function Profiles.visual(input)
    if not named(input) or not Catalog.id(input.model) or not Catalog.id(input.lookId) then
        return nil, "invalid-visual"
    end
    if (input.variationIds ~= nil and not uniqueIds(input.variationIds, input.lookId))
        or (input.requiredFeatures ~= nil and not uniqueIds(input.requiredFeatures)) then return nil, "invalid-features" end
    return Records.capture({
        id = input.id, name = input.name, revision = input.revision, model = input.model, lookId = input.lookId,
        variationIds = input.variationIds or {}, requiredFeatures = input.requiredFeatures or {},
    })
end

function Profiles.ai(input, support)
    if not named(input) then return nil, "invalid-ai" end
    if input.accuracy ~= nil then return nil, "accuracy-disabled" end
    local max, initial = input.maxHealth, input.initialHealth
    if max ~= nil or initial ~= nil then
        if not Records.integer(max) or not Records.integer(initial) or initial < 1 or initial > max then
            return nil, "invalid-health"
        end
        if not support or support.readback ~= true or not Records.integer(support.maxHealth)
            or max > support.maxHealth or initial < (support.minHealth or 1) then return nil, "unsupported-health" end
    end
    local profile = input.behaviorProfileId
    if profile == nil then profile = "vanilla_default" end
    if profile == "temporary_activity" then
        if not support or not support.temporaryActivity then return nil, "unsupported-behavior" end
        if not Catalog.id(input.activityId) or not Records.integer(input.durationMs) or input.durationMs == 0 then
            return nil, "invalid-adjustment"
        end
    elseif profile ~= "vanilla_default" or input.activityId ~= nil or input.durationMs ~= nil then
        return nil, "unsupported-behavior"
    end
    return Records.capture({
        id = input.id, name = input.name, revision = input.revision, maxHealth = max, initialHealth = initial,
        behaviorProfileId = profile, activityId = input.activityId, durationMs = input.durationMs,
    })
end

-- Prefixes allow AI and visual presets to share a local ID.
function Profiles.get(state, kind, id, revision)
    if not Catalog.id(id) then return nil, "invalid-profile-id" end
    local row = state.records[kind .. "_" .. id]
    if not row or row.kind ~= kind then return nil, "missing-" .. kind end
    if revision and row.revision ~= revision then return nil, "stale-profile" end
    return row.data
end

function Profiles.types(def)
    local types = {}
    if def.memberTypes == nil then return types end
    if not Records.list(def.memberTypes) then return nil, "invalid-types" end
    for _, item in ipairs(def.memberTypes) do
        if not named(item) or types[item.id] or not Catalog.id(item.npcPresetId) or not Catalog.id(item.aiTypeId) then
            return nil, "invalid-member-type"
        end
        types[item.id] = item
    end
    return types
end

local function permitted(pool, model, lookId)
    if not pool or pool == "inherit_faction" then return true end
    for _, pair in ipairs(pool) do
        if pair.model == model and pair.lookId == lookId then return true end
    end
    return false
end

function Profiles.resolve(state, def, typeId, territory, pins)
    if not def then return nil, "missing-faction" end
    local types, reason = Profiles.types(def)
    if not types then return nil, reason end
    local item = types[typeId]
    if not item then return nil, "missing-member-type" end
    if pins and (pins.factionId ~= def.id or pins.factionRevision ~= def.revision or pins.memberTypeId ~= typeId
        or pins.npcPresetId ~= item.npcPresetId or pins.aiTypeId ~= item.aiTypeId) then return nil, "stale-type" end
    local visual, issue = Profiles.get(state, "visual", item.npcPresetId, pins and pins.npcRevision)
    if not visual then return nil, issue end
    local ai, failure = Profiles.get(state, "ai", item.aiTypeId, pins and pins.aiRevision)
    if not ai then return nil, failure end
    local choices, ids = {}, {visual.lookId}
    for _, id in ipairs(visual.variationIds) do table.insert(ids, id) end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local selection, errorCode = Catalog.resolve(def, visual.model, id)
        if not selection then return nil, errorCode end
        local features = selection.look.features or {}
        for _, feature in ipairs(visual.requiredFeatures) do
            if not table.find(features, feature) then return nil, "missing-feature" end
        end
        if territory and not permitted(territory.population.modelPool, visual.model, id) then
            return nil, "territory-restriction"
        end
        table.insert(choices, {selection = selection, weight = selection.look.weight})
    end
    return {typeId = typeId, visual = visual, ai = ai, choices = choices}
end

function Profiles.composition(state, def, territory, composition, target)
    if not Records.list(composition) then return nil, "invalid-composition" end
    local result, total = {}, 0
    for _, row in ipairs(composition) do
        if type(row) ~= "table" or not Catalog.id(row.memberTypeId) or result[row.memberTypeId]
            or not Records.integer(row.count) then return nil, "invalid-count" end
        local info, reason = Profiles.resolve(state, def, row.memberTypeId, territory)
        if not info then return nil, reason end
        info.count = row.count
        result[row.memberTypeId] = info
        total += row.count
    end
    if total ~= target or total > territory.population.max then return nil, "composition-total" end
    return result
end

-- Run after staging all affected records so forward references are safe.
function Profiles.validate(state)
    for _, row in pairs(state.records) do
        local def = row.data
        if row.kind == "faction" and def.memberTypes ~= nil then
            local types, issue = Profiles.types(def)
            if not types then return issue end
            for id in pairs(types) do
                local _, reason = Profiles.resolve(state, def, id)
                if reason then return reason end
            end
        elseif row.kind == "territory" then
            local p = def.population
            if p.composition ~= nil then
                local _, reason = Profiles.composition(state, Factions.find(state, def.factionId), def, p.composition, p.target)
                if reason then return reason end
            end
            local mapping = state.mappings[def.id]
            if mapping and not mapping.pending then
                local _, reason = Profiles.composition(state, Factions.find(state, state.owners[def.id]),
                    def, mapping.composition, p.target)
                if reason then return reason end
            end
        end
    end
end

local function presetEdit(base, kind, draft, support, create)
    if not named(draft) then return nil, "invalid-profile" end
    local key = kind .. "_" .. draft.id
    local old = base.records[key]
    if old and (create or old.kind ~= kind) then return nil, "duplicate-profile" end
    local expected = if old then old.revision else 0
    if draft.revision ~= math.max(1, expected) then return nil, "stale-profile" end
    local input = table.clone(draft)
    input.revision = expected + 1
    local compiler = if kind == "visual" then Profiles.visual else Profiles.ai
    local data, reason = compiler(input, support)
    if not data then return nil, reason end
    return {id = key, expectedRevision = expected, kind = kind, data = data}
end

function Profiles.plan(base, cmd, nextState, support)
    if cmd.action == "profile-save" then
        if cmd.kind ~= "visual" and cmd.kind ~= "ai" then return nil, "invalid-kind" end
        local edit, issue = presetEdit(base, cmd.kind, cmd.draft, support, cmd.create)
        if not edit then return nil, issue end
        return {edit}
    end
    local patch = cmd.patch
    if type(patch) ~= "table" or patch.schemaVersion ~= 1 or not Records.list(patch.npcPresets)
        or not Records.list(patch.aiTypes) or type(patch.factionPatch) ~= "table"
        or type(patch.territoryPatch) ~= "table" then return nil, "invalid-patch" end
    local f, t = patch.factionPatch, patch.territoryPatch
    local faction, area = base.records[f.id], base.records[t.id]
    if not faction or faction.kind ~= "faction" or not area or area.kind ~= "territory"
        or area.data.factionId ~= f.id then return nil, "wrong-owner" end
    if f.expectedRevision ~= faction.revision or t.expectedRevision ~= area.revision then return nil, "stale-patch" end
    if not Records.list(f.memberTypes) or not Records.list(t.composition) then return nil, "invalid-patch" end
    local edits = {}
    for _, kind in ipairs({"visual", "ai"}) do
        local drafts = if kind == "visual" then patch.npcPresets else patch.aiTypes
        for _, draft in ipairs(drafts) do
            local edit, reason = presetEdit(base, kind, draft, support, true)
            if not edit then return nil, reason end
            table.insert(edits, edit)
        end
    end
    local fd = table.clone(faction.data)
    fd.memberTypes, fd.revision = f.memberTypes, faction.revision + 1
    table.insert(edits, {kind = "faction", id = f.id, expectedRevision = faction.revision, data = table.freeze(fd)})
    local td = table.clone(area.data)
    td.population = table.clone(td.population)
    td.population.composition = t.composition
    local areaEdits, reason = Territories.plan(base, Territories.command(base, td), nextState)
    if not areaEdits then return nil, reason end
    table.insert(edits, areaEdits[1])
    return edits
end

return table.freeze(Profiles)

local Catalog = require("@/catalog")
local Records = require("@/records")
local Sources = require("@/sources")
local Factions = require("@/factions")
local Profiles = require("@/profiles")
local Members = {}

function Members.command(state, action, area, options)
    local cmd = table.clone(options or {})
    cmd.action, cmd.area = action, area
    cmd.worldId, cmd.sessionId = state.worldId, state.sessionId
    cmd.expectedWorldRevision = state.worldRevision
    return cmd
end

local function residents(state, area)
    local rows = {}
    for _, row in pairs(state.records) do
        if row.kind == "resident" and row.data.homeTerritoryId == area then table.insert(rows, row) end
    end
    table.sort(rows, function(a, b) return a.data.serial < b.data.serial end)
    return rows
end

local function edit(data, old)
    return {kind = "resident", id = data.id, expectedRevision = if old then old.revision else 0,
        data = table.freeze(data), refs = table.freeze({data.factionId, data.homeTerritoryId})}
end

local function selectLook(def, site, info, streams, previous)
    if not info then
        local pool = site.population.modelPool
        local choice, stream = Catalog.select(def, streams.appearance, function(model, look)
            if not pool or pool == "inherit_faction" then return true end
            for _, pair in ipairs(pool) do
                if pair.model == model.model and pair.lookId == look.id then return true end
            end
            return false
        end)
        if not choice then return nil, stream end
        streams.appearance = stream
        return choice
    end
    if previous then
        for _, option in ipairs(info.choices) do
            if option.selection.model == previous.model and option.selection.lookId == previous.lookId then
                return option.selection
            end
        end
    end
    -- A fixed look consumes no randomness. Variations use only the approved pool.
    if #info.choices == 1 then return info.choices[1].selection end
    local stream, roll = Sources.draw(streams.appearance)
    streams.appearance = stream
    return Catalog.pick(info.choices, roll).selection
end

local function pin(data, info, choice)
    data.factionRevision = choice.factionRevision
    data.model, data.lookId, data.variation = choice.model, choice.lookId, choice.variation
    if info then
        data.memberTypeId = info.typeId
        data.npcPresetId, data.npcRevision = info.visual.id, info.visual.revision
        data.aiTypeId, data.aiRevision = info.ai.id, info.ai.revision
        data.ai = info.ai
    end
end

local function population(state, site)
    local def = Factions.find(state, state.owners[site.id])
    if not def then return nil, "missing-owner" end
    local mapping = state.mappings[site.id]
    if (mapping and mapping.pending) or (not mapping and def.id ~= site.factionId) then
        return nil, "mapping-required"
    end
    local composition = if mapping then mapping.composition else site.population.composition
    if composition == nil then return {[""] = {count = site.population.target}}, nil, def end
    local result, reason = Profiles.composition(state, def, site, composition, site.population.target)
    return result, reason, def
end

local function matches(info, data)
    for _, option in ipairs(info.choices) do
        if option.selection.model == data.model and option.selection.lookId == data.lookId then
            return option.selection
        end
    end
end

-- Preserve an untyped selection only if exactly one definition describes it.
local function migrate(data, groups, explicit)
    local selected, choice
    for key, group in pairs(groups) do
        if explicit and key ~= explicit then continue end
        local candidate = matches(group, data)
        if candidate then
            if selected then return nil, "ambiguous-type" end
            selected, choice = group, candidate
        end
    end
    if not selected then return nil, "unmapped-member" end
    pin(data, selected, choice)
    return selected
end

local function reconcile(base, site, counters, streams, assignments)
    local groups, reason, def = population(base, site)
    if not groups then return nil, reason end
    local edits, keys, changes = {}, {}, {}
    local remaining, more = 8, false
    for key, group in pairs(groups) do
        group.active, group.retained = {}, {}
        table.insert(keys, key)
    end
    table.sort(keys)
    local ordered = residents(base, site.id)
    local function modify(row)
        local data = changes[row.id] or table.clone(row.data)
        changes[row.id] = data
        return data
    end
    local function retire(row)
        if row.data.claim then
            if not row.data.deferred then modify(row).deferred = true end
        elseif row.data.status == "eligible" then
            local data = modify(row)
            data.status, data.deferred, data.outcome = "retired", nil, "surplus"
        end
    end
    for _, row in ipairs(ordered) do
        local data = row.data
        if data.status == "deceased" then continue end
        if data.factionId ~= def.id then
            retire(row)
            continue
        end
        local group = groups[data.memberTypeId or ""]
        if not group and data.memberTypeId == nil then
            local failure
            group, failure = migrate(modify(row), groups, assignments and assignments[row.id])
            if not group then return nil, failure end
        end
        if not group then
            if data.memberTypeId and not Profiles.types(def)[data.memberTypeId] then return nil, "missing-member-type" end
            retire(row)
        elseif data.status == "retired" then
            table.insert(group.retained, row)
        else
            table.insert(group.active, row)
        end
    end
    for _, key in ipairs(keys) do
        local group = groups[key]
        local need = group.count - #group.active
        -- Newest free members retire first. Claims are considered only after all free members.
        for i = #group.active, 1, -1 do
            local row = group.active[i]
            if need < 0 and not row.data.claim then retire(row) need += 1 end
        end
        for i = #group.active, 1, -1 do
            local row = group.active[i]
            if row.data.claim and need < 0 then
                retire(row)
                need += 1
            elseif row.data.deferred then
                modify(row).deferred = nil
            end
        end
        for _, row in ipairs(group.retained) do
            if need <= 0 then break end
            local data = modify(row)
            data.status, data.outcome = "eligible", nil
            need -= 1
        end
        if need > remaining then more = true end
        for _ = 1, math.min(remaining, need) do
            remaining -= 1
            local id
            repeat
                id = Sources.allocate(counters, base.records, "member")
                if not id then return nil, "id-limit" end
            until not base.retired[id] and not Factions.member(base, id)
            local info = if key ~= "" then group else nil
            local choice, problem = selectLook(def, site, info, streams)
            if not choice then return nil, problem end
            local data = {id = id, serial = counters.member, homeTerritoryId = site.id,
                factionId = def.id, status = "eligible", health = table.freeze({status = "unknown"})}
            pin(data, info, choice)
            table.insert(edits, edit(data))
            table.insert(edits, Factions.appearanceEdit(id, choice))
        end
    end
    for i = #ordered, 1, -1 do
        local row = ordered[i]
        if changes[row.id] then table.insert(edits, edit(changes[row.id], row)) end
    end
    return edits, nil, more
end

local function transfer(base, cmd, area, nextState)
    local site, owner = area.data, Factions.find(base, cmd.owner)
    if not owner then return nil, "missing-owner" end
    if cmd.composition ~= nil then
        local _, issue = Profiles.composition(base, owner, site, cmd.composition, site.population.target)
        if issue then return nil, issue end
    end
    local mappings, owners = table.clone(base.mappings), table.clone(base.owners)
    owners[site.id] = owner.id
    mappings[site.id] = table.freeze({pending = cmd.composition == nil, composition = cmd.composition})
    nextState.owners, nextState.mappings = table.freeze(owners), table.freeze(mappings)
    local draft, refs = table.clone(site), {site.factionId}
    draft.revision += 1
    if owner.id ~= site.factionId then table.insert(refs, owner.id) end
    return {{id = site.id, kind = "territory", expectedRevision = area.revision,
        data = table.freeze(draft), refs = table.freeze(refs)}}
end

function Members.plan(base, cmd, nextState, counters, streams)
    local area = base.records[cmd.area]
    if not area or area.kind ~= "territory" then return nil, "missing-territory" end
    if cmd.action == "reconcile" then
        if cmd.assignments ~= nil and type(cmd.assignments) ~= "table" then return nil, "invalid-assignments" end
        local changes, reason, more = reconcile(base, area.data, counters, streams, cmd.assignments)
        if changes then
            local pending = table.clone(base.pending)
            pending[cmd.area] = if more then true else nil
            nextState.pending = table.freeze(pending)
        end
        return changes, reason
    end
    if cmd.action == "transfer" then return transfer(base, cmd, area, nextState) end
    if not Records.list(cmd.members) or #cmd.members == 0 then return nil, "empty-selection" end
    local edits = {}
    for _, id in ipairs(cmd.members) do
        local row = base.records[id]
        if not row or row.kind ~= "resident" or row.data.homeTerritoryId ~= cmd.area
            or row.data.status ~= "eligible" then return nil, "wrong-member" end
        local data = table.clone(row.data)
        if cmd.action == "claim" then
            if not Catalog.id(cmd.claim) or data.claim then return nil, "claim-conflict" end
            data.claim = cmd.claim
        elseif cmd.action == "release" then
            if base.eventClaims.instances[cmd.claim] then return nil, "event-owned" end
            if not data.claim or data.claim ~= cmd.claim then return nil, "wrong-claim" end
            data.claim = nil
        elseif data.claim then return nil, "reserved"
        elseif cmd.action == "death" then
            data.status, data.outcome = "deceased", "death"
        elseif cmd.action == "refresh-member" then
            if data.factionId ~= base.owners[cmd.area] then return nil, "wrong-owner" end
            local def = Factions.find(base, data.factionId)
            local info, reason = Profiles.resolve(base, def, data.memberTypeId, area.data)
            if not info then return nil, reason end
            local choice = selectLook(def, area.data, info, streams, data)
            pin(data, info, choice)
            table.insert(edits, Factions.appearanceEdit(id, choice, Factions.member(base, id)))
        else return nil, "unknown-action" end
        table.insert(edits, edit(data, row))
    end
    return edits
end

function Members.report(state, area, ledger)
    local result = {roster = {}, members = {}, blocked = {}, active = 0, pending = 0, unplaced = 0, reserved = 0}
    local site = state.records[area].data
    result.requested = site.population.target
    local groups, issue = population(state, site)
    result.issue = issue
    for _, row in ipairs(residents(state, area)) do
        local data = row.data
        local bound = ledger and ledger.bindings[row.id]
        local physical = if bound then bound.status else "unplaced"
        if physical == "uncertain" then physical = "unknown" end
        local reason
        if data.status ~= "deceased" and data.memberTypeId then
            local def = Factions.find(state, data.factionId)
            local _, problem = Profiles.resolve(state, def, data.memberTypeId)
            reason = problem
        elseif data.status == "eligible" and groups and not groups[""] then
            reason = "migration-required"
        end
        if reason then result.blocked[row.id] = reason end
        local eligible = data.status == "eligible" and data.factionId == state.owners[area] and not issue and not reason
        if data.claim then result.reserved += 1 end
        if eligible then
            result[physical] = (result[physical] or 0) + 1
            if not data.claim then table.insert(result.roster, data) end
        end
        result.members[row.id] = {status = data.status, binding = physical, claim = data.claim,
            deferred = data.deferred, outcome = data.outcome, blocked = reason}
    end
    return result
end

return table.freeze(Members)

local Records = require("@/records")
local Catalog = require("@/catalog")
local Factions = require("@/factions")
local Profiles = require("@/profiles")
local Territories = require("@/territories")
local Storage = require("@/storage")
local Conflicts = require("@/conflicts")
local Events = require("@/events")
local Decisions = require("@/decisions")
local Checkpoint = {version = 2}

local fields = {"worldId", "worldRevision", "records", "retired", "owners", "mappings", "pending",
    "clock", "counters", "streams"}
local sections = {"conflictCursors", "eventClaims", "receipts", "commitments", "pendingDecisions"}
local forbidden = {
    sessionId = true, handle = true, pedHandle = true, entityHandle = true, liveHandle = true,
    nativeRequest = true, requestHandle = true, binding = true, ticket = true, callback = true, _part = true,
}

-- Deep authored structures are lifted to a shallow array in the same bank.
-- References to these subtrees are private to a single value.
local function encode(state, name, sequence)
    local parts = {}
    local function copy(value, depth, logical)
        if type(value) ~= "table" then return value end
        if logical > 16 or getmetatable(value) ~= nil then error("invalid-tree") end
        if depth == 7 then
            local subtree = copy(value, 2, logical)
            table.insert(parts, subtree)
            return {_part = #parts}
        end
        local result = {}
        for key, child in pairs(value) do
            if forbidden[key] then error("runtime-field") end
            result[key] = copy(child, depth + 1, logical + 1)
        end
        return result
    end
    local bank = {schemaVersion = Checkpoint.version, name = name, checkpointSeq = sequence, parts = parts}
    for _, key in ipairs(fields) do bank[key] = copy(state[key], 1, 1) end
    for _, key in ipairs(sections) do bank[key] = copy(state[key] or {}, 1, 1) end
    return bank
end

function Checkpoint.pack(state, name, sequence)
    if not Records.integer(sequence) or sequence < 1 then return nil, "sequence-limit" end
    if type(name) ~= "string" or #name > 128 or not name:find("%S") then return nil, "invalid-name" end
    local ok, bank = pcall(encode, state, name, sequence)
    if not ok then return nil, "nonpersistent-field" end
    local size, issue = Storage.measure(bank)
    if not size then return nil, issue end
    return bank, size
end

local function validateRecord(state, id, row, support)
    assert(Records.id(id) and row.id == id and Records.integer(row.revision) and row.revision > 0)
    assert(Records.integer(row.bindingGeneration) and Records.list(row.refs) and not state.retired[id])
    local data = row.data
    assert(type(data) == "table" and not Factions.builtins[id] and not Territories.builtins[id])
    for _, ref in ipairs(row.refs) do assert(state.records[ref] or Factions.builtins[ref]) end
    if row.kind == "resident" then
        local site = state.records[data.homeTerritoryId]
        local appearance = Factions.member(state, id)
        assert(site and site.kind == "territory" and data.id == id and Factions.find(state, data.factionId))
        assert(Records.integer(data.serial) and data.serial > 0 and data.serial <= state.counters.member)
        assert(id == "member_" .. tostring(data.serial) and appearance and appearance.kind == "appearance")
        local choice = appearance.data.desired
        assert(choice.factionId == data.factionId and choice.model == data.model and choice.lookId == data.lookId
            and choice.variation == data.variation)
        assert(data.status == "eligible" or data.status == "retired" or data.status == "deceased")
        if data.claim ~= nil then assert(Catalog.id(data.claim) and data.status == "eligible") end
        if data.memberTypeId then
            local faction = Factions.find(state, data.factionId)
            assert(Catalog.id(data.memberTypeId) and data.factionRevision <= faction.revision)
            assert(Profiles.get(state, "visual", data.npcPresetId).revision >= data.npcRevision)
            assert(Profiles.get(state, "ai", data.aiTypeId).revision >= data.aiRevision)
            assert(data.ai.id == data.aiTypeId and data.ai.revision == data.aiRevision and Profiles.ai(data.ai, support))
        end
        local health = data.health
        assert(health.status == "unknown" or health.status == "confirmed")
        if health.status == "confirmed" then
            assert(Records.integer(health.observed) and health.observed > 0
                and Records.integer(health.observedMax) and health.observed <= health.observedMax)
        end
    elseif row.kind == "appearance" then
        local desired = data.desired
        local faction = Factions.find(state, desired.factionId)
        assert(id == "appearance_" .. data.memberId and faction and desired.factionRevision <= faction.revision)
        assert(desired.lookId == desired.look.id and desired.variation == desired.look.variation
            and not Catalog.checkLook(desired.model, desired.look, desired.allowedSlots))
    elseif row.kind == "territory" then
        assert(data.id == id and data.revision == row.revision)
        assert(Territories.compile(data, Factions.find(state, data.factionId)))
        assert(Factions.find(state, state.owners[id]) and table.find(row.refs, state.owners[id])
            and table.find(row.refs, data.factionId))
    elseif row.kind == "faction" then
        assert(data.id == id and data.revision == row.revision and Catalog.compile(data))
    elseif row.kind == "ai" or row.kind == "visual" then
        assert(id == row.kind .. "_" .. data.id and data.revision == row.revision)
        local compile = if row.kind == "ai" then Profiles.ai else Profiles.visual
        assert(compile(data, support))
    else
        error("unsupported-record")
    end
end

local function validate(state, support)
    assert(Records.integer(state.worldRevision) and Records.integer(state.clock.worldTimeMs))
    assert(state.clock.carryMs >= 0 and state.clock.carryMs < 1)
    for _, key in ipairs({"selection", "timing", "appearance", "conflict"}) do
        local stream = state.streams[key]
        assert(stream.version == 1 and Records.integer(stream.state) and stream.state > 0 and stream.state < 2147483647)
    end
    for kind, n in pairs(state.counters) do assert(Records.id(kind) and Records.integer(n)) end
    for id, retired in pairs(state.retired) do assert(Records.id(id) and retired == true) end
    for id, row in pairs(state.records) do validateRecord(state, id, row, support) end
    for id in pairs(state.owners) do assert(state.records[id].kind == "territory") end
    for id, mapping in pairs(state.mappings) do
        assert(state.owners[id] and type(mapping.pending) == "boolean")
    end
    for id, pending in pairs(state.pending) do assert(state.owners[id] and pending == true) end
    assert(not Profiles.validate(state))
    Events.validate(state,support)
    Decisions.validate(state)
    for id, conflict in pairs(state.conflictCursors) do
        assert(id == conflict.id and Conflicts.valid(state, conflict))
    end
end

local function decode(bank, support)
    local parts, used = bank.parts, {}
    assert(Records.list(parts))
    local function copy(value, depth)
        assert(depth <= 16)
        if type(value) ~= "table" then return value end
        if value._part ~= nil then
            local index = value._part
            assert(Records.integer(index) and parts[index] and not used[index] and next(value, "_part") == nil
                and next(value) == "_part" and type(parts[index]) == "table" and not parts[index]._part)
            used[index] = true
            return copy(parts[index], depth)
        end
        local result = {}
        for key, child in pairs(value) do
            assert(not forbidden[key])
            result[key] = copy(child, depth + 1)
        end
        return table.freeze(result)
    end
    local state = {}
    for _, key in ipairs(fields) do
        assert(bank[key] ~= nil)
        state[key] = copy(bank[key], 1)
    end
    for _, key in ipairs(sections) do
        -- Schema 1 predates the five extension sections.
        local value = bank[key]
        if bank.schemaVersion == 1 and value == nil then value = {} end
        assert(type(value) == "table")
        if key == "eventClaims" and next(value) == nil then value = Events.empty() end
        state[key] = copy(value, 1)
    end
    for i = 1, #parts do assert(used[i]) end
    validate(state, support)
    return table.freeze(state)
end

function Checkpoint.unpack(bank, id, support)
    if type(bank) ~= "table" then return nil, "invalid-bank" end
    if type(bank.schemaVersion) == "number" and bank.schemaVersion > Checkpoint.version then
        return nil, "newer-schema"
    end
    if (bank.schemaVersion ~= 1 and bank.schemaVersion ~= Checkpoint.version) or bank.worldId ~= id
        or not Records.id(id) or not Records.integer(bank.checkpointSeq) or bank.checkpointSeq == 0
        or type(bank.name) ~= "string" or #bank.name > 128 or not bank.name:find("%S") then return nil, "invalid-bank" end
    local size, reason = Storage.measure(bank)
    if not size then return nil, reason end
    local ok, state = pcall(decode, bank, support)
    if not ok then return nil, "invalid-state" end
    return state, size
end

return table.freeze(Checkpoint)

local Records = require("@/records")
local Sources = require("@/sources")
local Catalog = {}

function Catalog.id(key)
    return Records.id(key) and key:match("^[a-z0-9_-]+$") ~= nil
end

local function named(s)
    return type(s) == "string" and s:find("%S") ~= nil
end

local function hex(s, digits)
    return type(s) == "string" and #s == digits + 2 and s:match("^0x%x+$") ~= nil
end

local function weight(n)
    return type(n) == "number" and n >= 0 and n < math.huge
end

local function metadata(row)
    if row.source == nil then row.source = "custom" end
    if row.build == nil then row.build = "unknown" end
    if row.verification == nil then row.verification = "untested" end
    if row.conflicts == nil then row.conflicts = {} end
    if row.revision == nil then row.revision = 1 end
    if not named(row.source) or not named(row.build) or not Records.list(row.conflicts)
        or not Records.integer(row.revision) or row.revision == 0 then return false end
    for _, conflict in ipairs(row.conflicts) do
        if not Catalog.id(conflict) then return false end
    end
    return row.verification == "untested" or row.verification == "unavailable" or row.verification == "verified"
end

-- These slots must survive every clothing operation, including whole outfits.
Catalog.body = table.freeze({head = true, skin = true, hair = true, body = true, eyes = true})
local slots = {top = true, legs = true, shoes = true}
Catalog.accessories = table.freeze({hat = true, glasses = true, watch = true, necklace = true})

function Catalog.checkLook(model, look, allowedSlots)
    if look.model ~= model then return "incompatible-model" end
    if look.kind == "model_default" then
        if look.outfit ~= nil or look.pieces ~= nil then return "mixed-look" end
    elseif look.kind == "outfit" then
        if not hex(look.outfit, 8) or look.pieces ~= nil then return "invalid-outfit" end
    elseif look.kind == "pieces" then
        if look.outfit ~= nil or not Records.list(look.pieces) or #look.pieces == 0 then return "invalid-pieces" end
        local occupied = {}
        for _, piece in ipairs(look.pieces) do
            if type(piece) ~= "table" or piece.model ~= model then return "incompatible-piece" end
            if not (slots[piece.slot] or Catalog.accessories[piece.slot]) or occupied[piece.slot]
                or (allowedSlots and not table.find(allowedSlots, piece.slot)) then return "incompatible-slot" end
            if not hex(piece.item, 8) then return "invalid-item" end
            if not hex(piece.variant, 8) then return "missing-variant" end
            occupied[piece.slot] = true
        end
        for _, conflict in ipairs(look.conflicts) do
            if occupied[conflict] then return "slot-conflict" end
        end
    else
        return "invalid-look-kind"
    end
    return nil
end

-- Build a canonical, deeply frozen copy. Leave the caller's draft untouched.
function Catalog.compile(input)
    if type(input) ~= "table" or input.schemaVersion ~= 1 or not Catalog.id(input.id)
        or not Records.integer(input.revision) or input.revision == 0 then return nil, "invalid-identity" end
    if not named(input.name) or (input.description ~= nil and type(input.description) ~= "string")
        or type(input.color) ~= "string" or not input.color:match("^#%x%x%x%x%x%x$") then
        return nil, "invalid-display"
    end
    if not Records.list(input.models) or #input.models == 0 then return nil, "empty-models" end
    local result = {
        schemaVersion = 1, id = input.id, revision = input.revision, name = input.name,
        description = input.description or "", color = input.color, models = {}, memberTypes = input.memberTypes,
    }
    local seen, total = {}, 0
    for _, original in ipairs(input.models) do
        if type(original) ~= "table" or not Catalog.id(original.model) then return nil, "invalid-model" end
        local model = table.clone(original)
        if model.model:sub(1, 2) == "0x" and not hex(model.model, 16) then return nil, "invalid-hash" end
        if model.hash ~= nil and not hex(model.hash, 16) then return nil, "invalid-hash" end
        if seen[model.model] then return nil, "duplicate-model" end
        seen[model.model] = true
        if not metadata(model) then return nil, "invalid-metadata" end
        if model.allowedSlots ~= nil then
            if not Records.list(model.allowedSlots) then return nil, "invalid-slots" end
            for _, slot in ipairs(model.allowedSlots) do
                if not (slots[slot] or Catalog.accessories[slot]) then return nil, "invalid-slots" end
            end
        end
        if not weight(model.weight) then return nil, "invalid-weight" end
        if not Records.list(original.looks) or #original.looks == 0 then return nil, "empty-looks" end
        local byId, subtotal = {}, 0
        model.looks = {}
        for _, source in ipairs(original.looks) do
            if type(source) ~= "table" or not Catalog.id(source.id) then return nil, "invalid-look" end
            local look = table.clone(source)
            if byId[look.id] then return nil, "duplicate-look" end
            if not metadata(look) then return nil, "invalid-metadata" end
            if look.model == nil then look.model = model.model end
            if look.variation == nil then look.variation = "base" end
            if not Catalog.id(look.variation) then return nil, "invalid-variation" end
            if look.features ~= nil then
                if not Records.list(look.features) then return nil, "invalid-features" end
                for _, feature in ipairs(look.features) do
                    if not Catalog.id(feature) then return nil, "invalid-features" end
                end
            end
            local reason = Catalog.checkLook(model.model, look, model.allowedSlots)
            if reason then return nil, reason end
            if not weight(look.weight) then return nil, "invalid-weight" end
            byId[look.id] = look
            if look.verification ~= "unavailable" then subtotal += look.weight end
            table.insert(model.looks, look)
        end
        local fallback = byId[model.defaultLookId]
        if not fallback or fallback.weight == 0 or fallback.verification == "unavailable" then
            return nil, "invalid-default"
        end
        if not weight(subtotal) or subtotal == 0 then return nil, "invalid-look-total" end
        if model.verification ~= "unavailable" then total += model.weight end
        table.sort(model.looks, function(a, b) return a.id < b.id end)
        table.insert(result.models, model)
    end
    if not weight(total) or total == 0 then return nil, "invalid-model-total" end
    table.sort(result.models, function(a, b) return a.model < b.model end)
    return Records.capture(result)
end

function Catalog.index(definition)
    local indexed = {}
    for _, model in ipairs(definition.models) do
        local looks = {}
        for _, look in ipairs(model.looks) do looks[look.id] = look end
        indexed[model.model] = {entry = model, looks = looks, default = looks[model.defaultLookId]}
    end
    return indexed
end

-- Live verification must come from the adapter, never from a user-supplied label.
local function eligible(model, look, filter)
    if model.weight == 0 or look.weight == 0 or model.verification == "unavailable"
        or look.verification == "unavailable" then return false end
    return filter == nil or filter(model, look) == true
end

function Catalog.liveAllowed(_model, _look)
    return false -- No verified combinations on the installed host yet.
end

function Catalog.pick(rows, roll)
    if not weight(roll) or roll >= 1 then return nil end
    local total, last = 0, nil
    for _, row in ipairs(rows) do total += row.weight end
    local threshold, sum = roll * total, 0
    for _, row in ipairs(rows) do
        if row.weight > 0 then
            sum += row.weight
            if threshold < sum then return row end
            last = row
        end
    end
    return last
end

local function resolve(def, model, look)
    return table.freeze({
        factionId = def.id, factionRevision = def.revision, model = model.model, hash = model.hash,
        modelRevision = model.revision, lookId = look.id, lookRevision = look.revision,
        variation = look.variation, look = look, usesDefault = model.defaultLookId == look.id,
        allowedSlots = model.allowedSlots,
    })
end

function Catalog.resolve(def, key, id, filter)
    local row = Catalog.index(def)[key]
    if not row then return nil, "missing-model" end
    local look = row.looks[id]
    if not look then return nil, "missing-look" end
    if not eligible(row.entry, look, filter) then return nil, "ineligible-look" end
    return resolve(def, row.entry, look)
end

function Catalog.select(def, stream, filter)
    local models, pools = {}, {}
    for _, model in ipairs(def.models) do
        local pool = {}
        for _, look in ipairs(model.looks) do
            if eligible(model, look, filter) then table.insert(pool, look) end
        end
        if #pool > 0 then
            table.insert(models, model)
            pools[model.model] = pool
        end
    end
    if #models == 0 then return nil, "no-eligible-look" end
    local nextStream, a = Sources.draw(stream)
    local final, b = Sources.draw(nextStream)
    local model = Catalog.pick(models, a)
    return resolve(def, model, Catalog.pick(pools[model.model], b)), final
end

return table.freeze(Catalog)

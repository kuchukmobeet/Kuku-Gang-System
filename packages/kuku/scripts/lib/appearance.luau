local Catalog = require("@/catalog")
local Factions = require("@/factions")
local Records = require("@/records")
local Appearance = {}
Appearance.__index = Appearance

-- This queue holds logical work only. No game handles or native dispatch.
Appearance.support = table.freeze({accessories = false, cosmeticProps = false})

function Appearance.new(world, propLimit)
    assert(Records.integer(propLimit))
    local self = setmetatable({
        world = world, pending = {}, applied = {}, props = {}, propCount = 0, propLimit = propLimit,
    }, Appearance)
    world:subscribe(function(fact, state)
        if fact.index == 1 then self:reconcile(state) end
    end)
    return self
end

-- Account for independently owned objects, even when attachment is disabled.
function Appearance:reserveProp(owner)
    if not Catalog.id(owner) or self.props[owner] or self.propCount >= self.propLimit then return nil end
    local token = table.freeze({})
    self.props[owner] = token
    self.propCount += 1
    return token
end

function Appearance:releaseProp(owner, token)
    if not token or self.props[owner] ~= token then return false end
    self.props[owner] = nil
    self.propCount -= 1
    return true
end

local function current(state, job)
    return state.sessionId == job.sessionId and Factions.member(state, job.id) == job.row
end

function Appearance:reconcile(state)
    for _, collection in ipairs({self.pending, self.applied}) do
        for id, entry in pairs(collection) do
            if not current(state, entry) then collection[id] = nil end
        end
    end
end

function Appearance:queue(id)
    local state = self.world.state
    local row = Factions.member(state, id)
    if not row or row.kind ~= "appearance" then return nil, "missing-member" end
    local desired = row.data.desired
    local reason = Catalog.checkLook(desired.model, desired.look)
    if reason then return nil, reason end
    if desired.look.accessories ~= nil and not Appearance.support.accessories then
        return nil, "accessories-disabled"
    end
    if desired.look.cosmeticProp ~= nil and not Appearance.support.cosmeticProps then
        return nil, "attachment-disabled"
    end
    if self.pending[id] and current(state, self.pending[id]) then return nil, "already-pending" end
    local job = table.freeze({
        id = id, sessionId = state.sessionId, row = row, generation = row.data.generation,
        preserve = Catalog.body, desired = desired,
    })
    self.pending[id] = job
    return job
end

-- A fallback is reported only after observation by the adapter. A failed
-- request alone establishes neither the requested look nor the fallback.
function Appearance:complete(job, result)
    local state = self.world.state
    if self.pending[job.id] ~= job or not current(state, job) then return false, "stale-job" end
    if result ~= "applied" and result ~= "model-default" and result ~= "unknown" then
        return false, "invalid-result"
    end
    self.pending[job.id] = nil
    self.applied[job.id] = table.freeze({
        id = job.id, sessionId = job.sessionId, row = job.row, status = result,
        model = job.desired.model,
        lookId = if result == "applied" then job.desired.lookId else nil,
        fallback = if result == "model-default" then "Original model appearance" else nil,
    })
    return true
end

return Appearance

-- Session-local adapter boundary. No built-in game operations.
local G = require("@/geometry")
local Records = require("@/records")
local Conflicts = require("@/conflicts")
local Field = {}
Field.__index = Field

function Field.new(tracker, adapter)
    return setmetatable({tracker = tracker, adapter = adapter}, Field)
end

-- A stopped clock, missing observation or fallback height cannot authorize
-- placement. A visible pause flag takes precedence over an advancing timer.
function Field.sample(previous, observation)
    local o = observation or {}
    local result = {pause = "unknown", status = "unknown", ready = false, elapsedMs = 0}
    if o.menu == "visible" or o.clockPaused == true or o.pauseFlag == true then
        result.pause = "paused"
    -- A visible menu stopped ticks and the first callback after resume
    -- reported 250 ms for only 17 ms of gameplay. Hitches can do this too.
    elseif o.deltaSeconds ~= nil and (not G.nonnegative(o.deltaSeconds) or o.deltaSeconds >= 0.25) then
        result.gap = true
    elseif o.clockPaused == false and o.pauseFlag == false and previous
        -- A separately sampled main menu can open and close between two
        -- script callbacks. Its epoch must change on any interruption.
        and o.menu == "hidden" and previous.menu == "hidden"
        and Records.integer(o.menuEpoch) and o.menuEpoch == previous.menuEpoch
        and Records.integer(previous.timer) and Records.integer(o.timer) and o.timer > previous.timer
        and o.timer - previous.timer < 250
        and previous.clockPaused == false and previous.pauseFlag == false
        and previous.worldReady == true and o.worldReady == true
        and previous.session ~= nil and previous.session == o.session then
        result.pause = "playing"
        result.elapsedMs = o.timer - previous.timer
    end
    if not G.point(o.position) then return result end
    if o.hit == true and G.finite(o.z) then
        result.z, result.status, result.ground = o.z, "exact", true
    elseif o.hit == false then
        result.z, result.status = o.position[3], "fallback"
    end
    result.floor, result.traversal = o.floor == true, o.nav == true
    result.ready = o.worldReady == true and result.pause == "playing" and result.status == "exact"
        and result.floor and result.traversal
    return result
end

function Field:read(ticket, operation, ...)
    if not self.tracker:owns(ticket) then return nil end
    local ok, value = pcall(self.adapter[operation], ticket, ...)
    if ok and self.tracker:owns(ticket) then return value end
    return nil
end

-- Explicit refusal is a known outcome. Exceptions and missing confirmation
-- after dispatch are ambiguous and the tracker quarantines the binding.
function Field:perform(ticket, operation, ...)
    local fn = self.adapter[operation]
    if type(fn) ~= "function" then return false end
    local args, accepted = table.pack(...), nil
    local confirmed = self.tracker:write(ticket, function(handle)
        accepted = fn(ticket, handle, table.unpack(args, 1, args.n))
        return type(accepted) == "boolean"
    end)
    return confirmed and accepted == true and self.tracker:owns(ticket)
end

-- ENTITY coordinates are a body origin above the floor. Persist and
-- compare the supporting surface from the same grounded observation.
local function footing(sample)
    if type(sample) ~= "table" or not G.point(sample.position) or sample.air ~= false
        or sample.hit ~= true or not G.finite(sample.floorZ) then return nil end
    local p = sample.position
    local offset = p[3] - sample.floorZ
    if offset < 0 or offset > 1.7 then return nil end
    return {p[1], p[2], sample.floorZ}
end

-- Sample position and health together. A failed read cannot imply death.
function Field:capture(ticket, conflictId)
    local w = self.tracker.world
    local state = w.state
    if not state.conflictCursors[conflictId] then return false end
    local sample = self:read(ticket, "snapshot")
    local point = footing(sample)
    if state ~= w.state or not point
        or not Records.integer(sample.health) then return false end
    local cmd = Conflicts.command(state, conflictId, "observe", {
        member = ticket.memberId, at = state.clock.worldTimeMs, exists = true,
        health = sample.health, position = point,
    })
    return w:conflictObservation(cmd, self.tracker.ledger, ticket)
end

function Field:attributes(returning)
    local adapter = {owns = function(ticket)
        return self.tracker:owns(ticket) and (not returning or Conflicts.returning(self.tracker.world.state,ticket) ~= nil)
    end}
    for _, name in ipairs({"getHealth", "getMaximum", "getActivity"}) do
        adapter[name] = function(ticket) return self:read(ticket, name) end
    end
    for _, name in ipairs({"setHealth", "setMaximum", "setActivity"}) do
        adapter[name] = function(ticket, value) return self:perform(ticket, name, value) end
    end
    return self.tracker.world:attributes(self.tracker.ledger, adapter)
end

-- A successful creation alone cannot resume a battle. Check the applied
-- look, actual position and health, then bind to the same return attempt.
function Field:rejoin(ticket)
    local world = self.tracker.world
    local c = Conflicts.returning(world.state, ticket)
    if not c or not self.tracker:owns(ticket) then return false, "stale-return" end
    local row = world.state.records[ticket.memberId]
    local data, old = row.data, c.observations[ticket.memberId]
    local function presented()
        local p = footing(self:read(ticket, "snapshot"))
        return type(data.lookId) == "string" and G.point(p) and G.distance(p, ticket.position) <= ticket.spacing
            and math.abs(p[3] - ticket.position[3]) <= 0.35
            and self:read(ticket, "look") == data.lookId
            and Conflicts.returning(world.state, ticket) == c
    end
    if not presented() then return false, "presentation-unconfirmed" end
    if old and old.health ~= nil then
        if not old.known or old.healthAt ~= old.at or not Records.integer(old.health) or old.health == 0 then
            return false, "unknown-health"
        end
        local b = self.tracker.ledger.bindings[ticket.memberId]
        if data.health.suspended then return false, "health-suspended" end
        if data.ai and data.ai.maxHealth and not b.healthSeen then
            local ok, reason = self:attributes(true):health(ticket, "conflict")
            if not ok then return false, reason end
        end
        if self:read(ticket, "getHealth") ~= old.health then return false, "health-unconfirmed" end
    end
    if not presented() then return false, "presentation-unconfirmed" end
    local cmd = Conflicts.command(world.state, c.id, "bound", {
        member = ticket.memberId, active = true, confirmed = true,
    })
    return world:conflictObservation(cmd, self.tracker.ledger, ticket)
end

function Field:counts(territory, requested)
    self.tracker:current()
    local counts = {requested = requested, pending = 0, present = 0, quarantined = 0, retiring = 0}
    for _, binding in pairs(self.tracker.ledger.bindings) do
        if binding.ticket.territoryId == territory then
            local key = if binding.status == "active" and self.tracker:owns(binding.ticket) then "present"
                elseif binding.status == "pending" then "pending"
                elseif binding.status == "retiring" then "retiring" else "quarantined"
            counts[key] += 1
        end
    end
    counts.shortfall = math.max(0, requested - counts.present - counts.pending)
    return counts
end

return table.freeze(Field)

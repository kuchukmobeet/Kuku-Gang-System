local Records = require("@/records")
local Conflicts = require("@/conflicts")
local Attributes = {}
Attributes.__index = Attributes

-- The adapter has to prove ownership independently of placement and must
-- confirm actual values. The package supplies no live adapter in Phase 04.
function Attributes.new(world, ledger, adapter)
    return setmetatable({world = world, ledger = ledger, adapter = adapter, overrides = {}, diagnostics = {},
        epoch = world.physicalEpoch, readbacks = {}}, Attributes)
end

function Attributes:failure(ticket, reason)
    self.diagnostics[ticket.memberId] = reason
    if self.world.report then pcall(self.world.report, reason) end
    return false, reason
end

function Attributes:current(ticket)
    if self.world.suspended or self.world.physicalBlocked or self.world.physicalEpoch ~= self.epoch then return nil end
    local state = self.world.state
    local row, binding = state.records[ticket.memberId], self.ledger.bindings[ticket.memberId]
    if ticket.sessionId ~= state.sessionId or not binding or binding.ticket ~= ticket or binding.status ~= "active"
        or not row or row.kind ~= "resident" or row.data.status ~= "eligible"
        or row.data.homeTerritoryId ~= ticket.territoryId or row.data.factionId ~= state.owners[ticket.territoryId] then
        return nil
    end
    local ok, owned = pcall(self.adapter.owns, ticket)
    if ok and owned == true then return row end
    return nil
end

local function call(self, ticket, row, operation, ...)
    if self:current(ticket) ~= row then return nil end
    local ok, value = pcall(self.adapter[operation], ticket, ...)
    if ok then return value end
    return nil
end

-- Initialization and restoration are explicit. Observation never resets
-- a wounded member. Only reconciliation can lift a partial-write suspension.
function Attributes:health(ticket, mode)
    local row = self:current(ticket)
    if not row then return self:failure(ticket, "unverified-binding") end
    local ai, old = row.data.ai, row.data.health
    if not ai or not ai.maxHealth then return true, "inherited" end
    local support = self.world.support
    local min = support.minHealth or 1
    if support.readback ~= true or not Records.integer(support.maxHealth)
        or ai.maxHealth > support.maxHealth or ai.initialHealth < min then
        return self:failure(ticket, "unsupported-health")
    end
    if old.suspended and mode ~= "reconcile" then return self:failure(ticket, "health-suspended") end
    local binding = self.ledger.bindings[ticket.memberId]
    local function record(observation, reason)
        if self:current(ticket) ~= row then return self:failure(ticket, "binding-changed") end
        local ok, issue = self.world:recordHealth(row, observation)
        if not ok then return self:failure(ticket, issue) end
        if reason then return self:failure(ticket, reason) end
        self.diagnostics[ticket.memberId] = nil
        return true
    end
    if mode == "observe" or mode == "reconcile" then
        binding.healthSeen = true
        local max = call(self, ticket, row, "getMaximum")
        local value = call(self, ticket, row, "getHealth")
        if max ~= ai.maxHealth or not Records.integer(value) or value < min or value > max then
            return record({status = "unknown", initialized = old.initialized, suspended = old.suspended}, "unknown-health")
        end
        return record({status = "confirmed", observedMax = max, observed = value, initialized = true})
    end
    local desired
    if mode == "initialize" then
        if old.initialized then return false, "already-initialized" end
        desired = ai.initialHealth
    elseif mode == "conflict" then
        if binding.healthSeen then return false, "already-bound" end
        local c = Conflicts.returning(self.world.state, ticket)
        local sample = c and c.observations[ticket.memberId]
        if not sample or not sample.known or sample.healthAt ~= sample.at
            or not Records.integer(sample.health) or sample.health < min or sample.health > ai.maxHealth then
            return self:failure(ticket, "unknown-health")
        end
        desired = sample.health
    elseif mode == "restore" then
        desired = old.observed
        if not old.initialized or old.status ~= "confirmed" or not Records.integer(desired)
            or desired < min or desired > ai.maxHealth then return self:failure(ticket, "unknown-health") end
        if binding.healthSeen then return false, "already-bound" end
    else return false, "invalid-mode" end

    local partial = {status = "unknown", initialized = old.initialized, suspended = true}
    binding.healthSeen = true
    local observed = {requestedMax = ai.maxHealth, requested = desired}
    self.readbacks[ticket.memberId] = observed
    if call(self, ticket, row, "setMaximum", ai.maxHealth) ~= true then return record(partial, "maximum-write-failed") end
    observed.maximum = call(self, ticket, row, "getMaximum")
    if observed.maximum ~= ai.maxHealth then return record(partial, "maximum-unconfirmed") end
    partial.observedMax = ai.maxHealth
    if call(self, ticket, row, "setHealth", desired) ~= true then return record(partial, "health-write-failed") end
    observed.health = call(self, ticket, row, "getHealth")
    -- The current-health setter can raise the maximum as a side effect.
    observed.finalMaximum = call(self, ticket, row, "getMaximum")
    if observed.finalMaximum ~= ai.maxHealth then
        partial.observedMax = nil
        return record(partial, "maximum-changed")
    end
    if observed.health ~= desired then return record(partial, "health-unconfirmed") end
    return record({status = "confirmed", initialized = true, observedMax = ai.maxHealth, observed = desired})
end

-- Optional, temporary adjustment. A later game task takes precedence.
function Attributes:start(ticket)
    local row = self:current(ticket)
    if not row then return self:failure(ticket, "unverified-binding") end
    local ai = row.data.ai
    if not ai or ai.behaviorProfileId == "vanilla_default" then return true, "inherited" end
    if ai.behaviorProfileId ~= "temporary_activity" or self.world.support.temporaryActivity ~= true then
        return self:failure(ticket, "unsupported-behavior")
    end
    if self.overrides[row.id] then return false, "already-running" end
    local previous = call(self, ticket, row, "getActivity")
    if previous == nil or call(self, ticket, row, "setActivity", ai.activityId) ~= true then
        return self:failure(ticket, "activity-refused")
    end
    self.overrides[row.id] = {
        ticket = ticket, activity = ai.activityId, previous = previous,
        expiresMs = self.world.state.clock.worldTimeMs + ai.durationMs,
    }
    return true
end

function Attributes:interrupt(ticket)
    local entry = self.overrides[ticket.memberId]
    if not entry or entry.ticket ~= ticket then return false, "no-override" end
    self.overrides[ticket.memberId] = nil
    local row = self:current(ticket)
    if not row then return self:failure(ticket, "binding-changed") end
    local active = call(self, ticket, row, "getActivity")
    if active == nil then return self:failure(ticket, "activity-unknown") end
    if active ~= entry.activity then return true, "superseded" end
    if call(self, ticket, row, "setActivity", entry.previous) ~= true then
        return self:failure(ticket, "restore-failed")
    end
    if call(self, ticket, row, "getActivity") ~= entry.previous then
        return self:failure(ticket, "restore-unconfirmed")
    end
    return true, "restored"
end

function Attributes:tick()
    for _, entry in pairs(self.overrides) do
        if self.world.state.clock.worldTimeMs >= entry.expiresMs or not self:current(entry.ticket) then
            self:interrupt(entry.ticket)
        end
    end
end

return Attributes

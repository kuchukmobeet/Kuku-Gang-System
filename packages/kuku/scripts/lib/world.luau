local Records = require("@/records")
local Transition = require("@/transition")
local Sources = require("@/sources")
local Factions = require("@/factions")
local Territories = require("@/territories")
local Profiles = require("@/profiles")
local Members = require("@/members")
local Attributes = require("@/attributes")
local Conflicts = require("@/conflicts")
local Events = require("@/events")
local Decisions = require("@/decisions")
local World = {}
World.__index = World

function World.new(id, seed, report, support)
    assert(Records.id(id))
    return setmetatable({
        physicalEpoch = table.freeze({}),
        state = table.freeze({
            worldId = id, sessionId = table.freeze({}), worldRevision = 0,
            records = table.freeze({}), counters = table.freeze({}), retired = table.freeze({}),
            streams = Sources.streams(seed), owners = table.freeze({}),
            mappings = table.freeze({}), pending = table.freeze({}),
            conflictCursors = table.freeze({}),
            receipts = table.freeze({}), commitments = table.freeze({}),
            eventClaims = Events.empty(),
            pendingDecisions = table.freeze({}),
            clock = table.freeze({worldTimeMs = 0, carryMs = 0}),
        }),
        support = support or {}, report = report, subscribers = {}, publishing = false, blocked = {},
    }, World)
end

-- In-memory saves share only deeply frozen data. Durable decoding belongs to Phase 05.
function World:save()
    local snapshot = table.clone(self.state)
    snapshot.sessionId = nil
    return table.freeze(snapshot)
end

function World.reopen(snapshot, report, support)
    local world = World.new(snapshot.worldId, 1, report, support)
    local restored = table.clone(snapshot)
    restored.sessionId = world.state.sessionId
    world.state = table.freeze(restored)
    return world
end

function World:advance(seconds, playing)
    if self.publishing or self.suspended then return end
    local clock = Sources.advance(self.state.clock, seconds, playing)
    if clock ~= self.state.clock then
        local nextState = table.clone(self.state)
        nextState.clock = clock
        self.state = table.freeze(nextState)
    end
end

function World:subscribe(fn)
    table.insert(self.subscribers, fn)
end

-- Work only on captured plain data. No host calls or callbacks during staging.
local function stage(base, command, support, evidence)
    if command.worldId ~= base.worldId or not rawequal(command.sessionId, base.sessionId) then
        return nil, "wrong-session"
    end
    if command.expectedWorldRevision ~= base.worldRevision then return nil, "stale-world" end
    local nextState = table.clone(base)
    nextState.worldRevision += 1
    if not Records.integer(nextState.worldRevision) then return nil, "revision-limit" end
    local rows = table.clone(base.records)
    local counters = table.clone(base.counters)
    local streams = table.clone(base.streams)
    local changes = command.changes
    local retired = table.clone(base.retired)
    if command.action ~= nil then
        if changes ~= nil then return nil, "mixed-command" end
        local reason
        local action = command.action
        if action == "decision" then
            changes, reason = Decisions.plan(base,command,nextState,counters,streams,support)
        elseif action == "event" then
            changes, reason = Events.plan(base, command, nextState, counters, streams, support)
        elseif action == "conflict" then
            if (command.op == "observe" or command.op == "bound") and not evidence then return nil, "unverified-binding" end
            changes, reason = Conflicts.plan(base, command, nextState, counters, streams)
            local c = nextState.conflictCursors[command.id]
            if changes and c.eventId and c.mode == "resolved" then
                local released, issue = Events.closeConflict(base, nextState, c)
                if not released then return nil, issue end
                for _, edit in ipairs(released) do table.insert(changes,edit) end
            end
        elseif action == "record-health" and evidence then
            if base.records[evidence.row.id] ~= evidence.row then return nil, "stale-record" end
            local data = table.clone(evidence.row.data)
            data.health = evidence.health
            changes = {{kind = "resident", id = evidence.row.id, expectedRevision = evidence.row.revision,
                refs = evidence.row.refs, data = table.freeze(data)}}
        elseif action == "reconcile" or action == "claim" or action == "release" or action == "transfer"
            or action == "refresh-member" or action == "death" then
            changes, reason = Members.plan(base, command, nextState, counters, streams)
            if changes and action == "reconcile" and #changes == 0 and not base.pending[command.area] then
                return base, table.freeze({})
            end
        elseif action == "member-patch" or action == "profile-save" then
            changes, reason = Profiles.plan(base, command, nextState, support)
        elseif command.action == "territory-save" then
            changes, reason = Territories.plan(base, command, nextState)
        else
            changes, reason = Factions.plan(base, command, counters, streams)
        end
        if not changes then return nil, reason end
    end
    if not Records.list(changes) or (#changes == 0 and command.action ~= "reconcile"
        and command.action ~= "conflict" and command.action ~= "event"
        and command.action ~= "decision") then return nil, "empty-update" end
    local facts, seen = {}, {}
    for index, edit in ipairs(changes) do
        if type(edit) ~= "table" or not Records.id(edit.kind) or #edit.kind > 60
            or type(edit.data) ~= "table" or (edit.refs ~= nil and not Records.list(edit.refs))
            or (edit.rebind ~= nil and type(edit.rebind) ~= "boolean") then
            return nil, "invalid-edit"
        end
        if command.action == nil and (edit.kind == "faction" or edit.kind == "appearance"
            or edit.kind == "territory" or edit.kind == "visual" or edit.kind == "ai"
            or edit.kind == "resident" or edit.remove ~= nil) then
            return nil, "protected-kind"
        end
        local id = edit.id
        if id == nil then id = Sources.allocate(counters, rows, edit.kind) end
        if not Records.id(id) or seen[id] then return nil, "invalid-id" end
        if retired[id] or Factions.builtins[id] or Territories.builtins[id] then return nil, "reserved-id" end
        seen[id] = true
        local old = rows[id]
        local revision = if old then old.revision else 0
        if edit.expectedRevision ~= revision then return nil, "stale-record" end
        if old and old.kind ~= edit.kind then return nil, "kind-mismatch" end
        if not Records.integer(revision + 1) then return nil, "revision-limit" end
        local generation = if old then old.bindingGeneration else 0
        local roll
        if edit.draw ~= nil then
            if not streams[edit.draw] then return nil, "unknown-stream" end
            streams[edit.draw], roll = Sources.draw(streams[edit.draw])
        end
        if edit.remove then
            rows[id] = nil
            retired[id] = true
        else
            rows[id] = table.freeze({
                id = id, kind = edit.kind, revision = revision + 1,
                bindingGeneration = generation + (if edit.rebind then 1 else 0),
                data = edit.data, refs = edit.refs or table.freeze({}),
            })
        end
        facts[index] = table.freeze({
            worldId = base.worldId, worldRevision = nextState.worldRevision,
            index = index, id = id, revision = revision + 1, draw = edit.draw, roll = roll,
            removed = edit.remove,
        })
    end
    -- Allow forward references within the transaction.
    for id in pairs(seen) do
        if not rows[id] then continue end
        if rows[id].kind == "faction" and base.records[id] then
            for _, row in pairs(rows) do
                if row.kind == "territory" and table.find(row.refs, id)
                    and not Territories.compatible(row.data, rows[id].data) then
                    return nil, "territory-look-in-use"
                end
            end
        end
        for _, ref in ipairs(rows[id].refs) do
            if not Records.id(ref) or not (rows[ref] or Factions.builtins[ref]) then return nil, "missing-reference" end
        end
    end
    nextState.records = table.freeze(rows)
    if command.action == "event" or command.action == "conflict" then Decisions.feedback(nextState,base) end
    if command.action == "event" or command.action == "decision" then
        table.insert(facts, table.freeze({worldId = base.worldId, worldRevision = nextState.worldRevision,
            index = #facts + 1, id = command.id, operation = command.op}))
    elseif command.action == "conflict" then
        local c = nextState.conflictCursors[command.id]
        table.insert(facts, table.freeze({worldId = base.worldId, worldRevision = nextState.worldRevision,
            id = c.id, index = #facts + 1, revision = c.revision, mode = c.mode, phase = c.phase}))
    elseif command.action == "delete" then
        if base.pendingDecisions[command.id] then return nil,"decision-reference" end
        for _, c in pairs(nextState.conflictCursors) do
            if table.find(c.factions, command.id) then return nil, "conflict-reference" end
        end
    end
    if command.action == "profile-save" or command.action == "member-patch" or command.action == "territory-save"
        or command.action == "save" or command.action == "duplicate" then
        local issue = Profiles.validate(nextState)
        if issue then return nil, issue end
    end
    local pending = table.clone(nextState.pending)
    if command.action == "release" or command.action == "death" then pending[command.area] = true end
    for id in pairs(seen) do
        local row = rows[id]
        if row and row.kind == "territory" then
            local mapping = nextState.mappings[id]
            if mapping and mapping.pending then pending[id] = nil
            elseif mapping or row.data.population.composition then pending[id] = true end
        end
    end
    nextState.pending = table.freeze(pending)
    nextState.retired = table.freeze(retired)
    nextState.counters = table.freeze(counters)
    nextState.streams = table.freeze(streams)
    return table.freeze(nextState), table.freeze(facts)
end

function World:reconcileNext()
    -- A broken reference in one site must not starve the remaining sites.
    -- Retry a blocked site after a data change, never on clock steps alone.
    local first, following
    for id in pairs(self.state.pending) do
        if self.blocked[id] == self.state.worldRevision then continue end
        if not first or id < first then first = id end
        if self.cursor and id > self.cursor and (not following or id < following) then following = id end
    end
    local area = following or first
    if not area then return true end
    self.cursor = area
    local ok, result = self:apply(Members.command(self.state, "reconcile", area))
    self.blocked[area] = if ok then nil else self.state.worldRevision
    return ok, result
end

-- Only eligible residents can request a new placement. Held bindings remain
-- in the shared ledger until their independent departure is confirmed.
function World:placeResidents(runtime, player, passes, probe, dispatch, environment)
    if self.suspended or self.physicalBlocked then return {}, {}, {}, "reconciliation-required" end
    local rosters = {}
    local fighting = {}
    for _, c in pairs(self.state.conflictCursors) do
        if c.mode ~= "resolved" then
            for _, id in ipairs(c.members) do fighting[id] = true end
        end
    end
    for id in pairs(self.state.owners) do
        rosters[id] = {}
        for _, member in ipairs(Members.report(self.state, id, runtime.ledger).roster) do
            if not fighting[member.id] then table.insert(rosters[id], member) end
        end
    end
    local tickets, reports, events = runtime:step(self.state, player, rosters, passes, probe, dispatch, environment)
    -- The placement ledger lives outside checkpoints. Keep a reference so
    -- delayed arrivals and departures are visible without a new placement.
    self.placements = {runtime=runtime, epoch=self.physicalEpoch}
    Conflicts.transitions(self, events)
    return tickets, reports, events
end

function World:placementUsage(session)
    local link = self.placements
    if not link or self.suspended or self.physicalBlocked or link.epoch ~= self.physicalEpoch
        or self.state.sessionId ~= session or link.runtime.session ~= session then return nil end
    local ledger = link.runtime.ledger
    local usage = {limit=ledger.limit, dispatched=0, count=0, active=0, pending=0, retiring=0, uncertain=0}
    for _, binding in pairs(ledger.bindings) do
        local status = binding.status
        if binding.ticket.sessionId ~= session or (status ~= "active" and status ~= "pending"
            and status ~= "retiring" and status ~= "uncertain") then return nil end
        usage[status] += 1
        if binding.dispatched then usage.dispatched += 1 end
        usage.count += 1
    end
    if usage.count ~= ledger.count then return nil end
    return table.freeze(usage)
end

function World:confirmTeardown(sessionId, proof)
    if self.suspended or not self.physicalBlocked or sessionId ~= self.state.sessionId
        or not Transition.consume(self, proof) then return false end
    self.physicalBlocked = false
    return true
end

local function commit(self, command, evidence)
    if self.suspended then return false, "inactive-world" end
    if self.publishing then return false, "publishing" end
    local captured, reason = Records.capture(command)
    if not captured then return false, reason end
    local state, facts = stage(self.state, captured, self.support, evidence)
    if not state then return false, facts end
    if self.admit and state ~= self.state then
        local ok, issue = self.admit(state)
        if not ok then return false, issue end
    end
    self.state = state
    self.publishing = true
    local count = #self.subscribers
    for _, fact in ipairs(facts) do
        for index = 1, count do
            if not pcall(self.subscribers[index], fact, state) then
                pcall(self.report, "subscriber-failed")
            end
        end
    end
    self.publishing = false
    return true, facts
end

function World:apply(command)
    return commit(self, command)
end

function World:conflictObservation(cmd, ledger, ticket)
    local binding = ledger.bindings[cmd.member]
    if self.suspended or self.physicalBlocked or not binding or binding.ticket ~= ticket or binding.status ~= "active"
        or ticket.sessionId ~= self.state.sessionId or cmd.action ~= "conflict"
        or (cmd.op ~= "observe" and cmd.op ~= "bound") then return false, "unverified-binding" end
    local c = self.state.conflictCursors[cmd.id]
    if cmd.op == "bound" then
        if not c or Conflicts.returning(self.state, ticket) ~= c then return false, "stale-return" end
    elseif c and table.find(c.pending, cmd.member) then
        return false, "pending-return"
    end
    return commit(self, cmd, true)
end

function World:attributes(ledger, adapter)
    return Attributes.new(self, ledger, adapter)
end

function World:recordHealth(row, health)
    local captured = Records.capture(health)
    if not captured or row.kind ~= "resident" then return false, "invalid-observation" end
    return commit(self, Members.command(self.state, "record-health", row.data.homeTerritoryId),
        {row = row, health = captured})
end

return World

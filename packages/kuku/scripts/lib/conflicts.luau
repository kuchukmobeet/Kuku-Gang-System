local Records = require("@/records")
local Catalog = require("@/catalog")
local Factions = require("@/factions")
local Members = require("@/members")
local Sources = require("@/sources")
local G = require("@/geometry")
local Conflicts = {}

function Conflicts.command(state, id, op, fields)
    local cmd = Members.command(state, "conflict", fields and fields.area, fields)
    local old = state.conflictCursors[id]
    cmd.id, cmd.op = id, op
    cmd.expectedRevision = if old then old.revision else 0
    cmd.generation = if old then old.generation else 0
    return cmd
end

local function validProfile(p)
    return type(p) == "table" and Catalog.id(p.id) and Records.integer(p.revision) and p.revision > 0
        and p.enabled == true and type(p.allowOwnershipChange) == "boolean" and type(p.offscreenEnabled) == "boolean"
        and Records.list(p.durationSeconds) and #p.durationSeconds == 2
        and Records.integer(p.durationSeconds[1]) and p.durationSeconds[1] > 0
        and Records.integer(p.durationSeconds[2]) and Records.integer(p.durationSeconds[2] * 1000) and p.durationSeconds[2] >= p.durationSeconds[1]
        and G.finite(p.offscreenIntervalSeconds) and Records.integer(p.offscreenIntervalSeconds * 1000)
        and p.offscreenIntervalSeconds > 0 and Records.integer(p.maxConcurrentPerTerritory)
        and p.maxConcurrentPerTerritory > 0 and p.advanceWhileGameClosed ~= true
end

function Conflicts.valid(state, c)
    if not Catalog.id(c.id) or c.worldId ~= state.worldId or not validProfile(c.profile)
        or not Records.integer(c.revision) or c.revision == 0 or not Records.integer(c.generation)
        or not Records.integer(c.cursor) or c.cursor > state.clock.worldTimeMs
        or not Records.integer(c.durationMs) or c.durationMs < 1 or not Records.integer(c.elapsedMs)
        or c.elapsedMs > c.durationMs or not state.owners[c.area] or not Records.list(c.factions)
        or #c.factions < 2 or not Records.list(c.members) then return false end
    local modes = {live = true, capturing = true, offscreen = true, restoring = true, resolved = true}
    if not modes[c.mode] or (c.mode == "resolved") ~= (c.result ~= nil) then return false end
    if c.cutoff and (not Records.integer(c.cutoff) or c.cutoff < c.cursor or c.cutoff > state.clock.worldTimeMs) then return false end
    local seen = {}
    for _, id in ipairs(c.factions) do
        if seen[id] or not Factions.find(state, id) then return false end
        seen[id] = true
    end
    local people = {}
    for _, id in ipairs(c.members) do
        local row = state.records[id]
        if people[id] or not row or row.kind ~= "resident" or not seen[row.data.factionId] then return false end
        people[id] = true
    end
    return true
end

local function start(base, cmd, streams)
    local p = cmd.profile
    if not validProfile(p) or (cmd.members ~= nil and not Records.list(cmd.members)) or not base.owners[cmd.area] or not Records.list(cmd.factions)
        or not table.find(cmd.factions, base.owners[cmd.area]) then return nil, "invalid-conflict" end
    local count = 0
    for _, other in pairs(base.conflictCursors) do
        if other.mode == "resolved" then continue end
        if other.area == cmd.area then count += 1 end
        for _, id in ipairs(cmd.members or {}) do
            if table.find(other.members, id) then return nil, "already-fighting" end
        end
    end
    if count >= p.maxConcurrentPerTerritory then return nil, "conflict-cap" end
    local now = base.clock.worldTimeMs
    local nextStream, roll = Sources.draw(streams.conflict)
    local min, max = p.durationSeconds[1], p.durationSeconds[2]
    local duration = (min + math.floor(roll * (max - min + 1))) * 1000
    local c = {id = cmd.id, worldId = base.worldId, revision = 1, generation = 1,
        area = cmd.area, areaRevision = base.records[cmd.area].revision, profile = p,
        factions = cmd.factions, members = cmd.members or {}, mode = if cmd.live then "live" else "offscreen",
        phase = "active", startedMs = now, cursor = now, durationMs = duration, elapsedMs = 0,
        observations = {}, pending = {}, random = nextStream, eventId = cmd.eventId}
    if not Conflicts.valid(base, c) then return nil, "invalid-participants" end
    for _, id in ipairs(c.members) do
        if base.records[id].data.status ~= "eligible" then return nil, "ineligible-member" end
        if base.records[id].data.claim then return nil,"busy-member" end
    end
    streams.conflict = nextStream
    return c
end

local function finish(c, base, winner)
    c.mode, c.phase, c.generation = "resolved", "resolved", c.generation + 1
    c.result = {key = "resolution_" .. c.id, owner = winner or base.owners[c.area], timeMs = c.cursor}
    c.cutoff, c.returnMs, c.deadline = nil, nil, nil
end

local function advance(c, base, untilMs)
    local delta = math.min(untilMs - c.cursor, c.durationMs - c.elapsedMs)
    c.elapsedMs += delta
    c.cursor += delta
    if c.elapsedMs * 4 >= c.durationMs * 3 and c.phase == "active" then
        c.phase, c.windingAt = "winding_down", math.ceil(c.durationMs * 0.75)
    end
    if c.elapsedMs >= c.durationMs then finish(c, base) end
end

local function due(c, now)
    if c.mode ~= "offscreen" then return nil end
    if not c.profile.offscreenEnabled and now > c.cursor then return c.cursor end
    local time = c.cursor + c.profile.offscreenIntervalSeconds * 1000
    if c.cutoff then time = math.min(time, c.cutoff) end
    if time <= now then return time end
    return nil
end

local function update(c, base, cmd, nextState, counters, streams)
    local op, now = cmd.op, base.clock.worldTimeMs
    if c.mode == "resolved" then return nil, "already-resolved" end
    if op == "observe" and (c.mode == "live" or c.mode == "capturing") then
        if not table.find(c.members, cmd.member) or not Records.integer(cmd.at) or cmd.at > now
            or (c.mode == "capturing" and cmd.at > c.cursor) then return nil, "invalid-observation" end
        local old = c.observations[cmd.member] or {}
        if old.at and cmd.at < old.at then return nil, "old-observation" end
        local sample = table.clone(old)
        sample.at, sample.known = cmd.at, cmd.exists == true
        if sample.known then
            if Records.integer(cmd.health) then sample.health, sample.healthAt = cmd.health, cmd.at end
            if G.point(cmd.position) then sample.position, sample.positionAt = cmd.position, cmd.at end
        end
        c.observations = table.clone(c.observations)
        c.observations[cmd.member] = sample
    elseif op == "exit" and c.mode == "live" and cmd.sustained == true then
        advance(c, base, now)
        if c.mode ~= "resolved" then
            c.mode, c.generation, c.captureMs = "capturing", c.generation + 1, now
        end
    elseif op == "settle" and c.mode == "capturing" and cmd.settled == true then
        c.mode, c.cutoff, c.returnMs = "offscreen", c.returnMs, nil
    elseif op == "return" and c.mode == "capturing" then
        if c.returnMs then return nil, "already-returning" end
        c.returnMs = now
    elseif op == "return" and c.mode == "offscreen" then
        if c.cutoff then return nil, "already-returning" end
        if c.retryMs and now < c.retryMs then return nil, "restore-backoff" end
        c.cutoff = now
    elseif op == "interval" and c.mode == "offscreen" then
        local target = due(c, now)
        if not target then return nil, "not-due" end
        if c.profile.offscreenEnabled then advance(c, base, target)
        else c.cursor = c.cutoff or now end
        if c.mode ~= "resolved" and c.cutoff and c.cursor == c.cutoff then
            c.mode, c.cutoff, c.generation = "restoring", nil, c.generation + 1
            c.deadline, c.pending = now + 10000, c.members
        end
    elseif op == "leave" and c.mode == "offscreen" and c.cutoff then
        c.cutoff, c.generation = nil, c.generation + 1
    elseif op == "leave" and c.mode == "capturing" and c.returnMs then
        c.returnMs, c.generation = nil, c.generation + 1
    elseif (op == "leave" or op == "timeout") and c.mode == "restoring" then
        if op == "timeout" and now < c.deadline then return nil, "not-due" end
        c.mode, c.cursor, c.generation = "offscreen", now, c.generation + 1
        c.deadline = nil
        if op == "timeout" then c.retryMs = now + 5000 end
    elseif op == "bound" and (c.mode == "restoring" or c.mode == "live") then
        local index = table.find(c.pending, cmd.member)
        if not index or not cmd.active or not cmd.confirmed then return nil, "not-confirmed" end
        c.pending = table.clone(c.pending)
        table.remove(c.pending, index)
        if c.mode == "restoring" then c.mode, c.cursor, c.deadline = "live", now, nil end
    elseif op == "resolve" and c.mode == "offscreen" then
        local area = base.records[c.area]
        if cmd.areaRevision ~= area.revision or area.revision ~= c.areaRevision then return nil, "stale-territory" end
        if cmd.winner and not table.find(c.factions, cmd.winner) then return nil, "invalid-winner" end
        if cmd.winner and cmd.winner ~= base.owners[c.area] then
            if not c.profile.allowOwnershipChange then return nil, "ownership-disabled" end
            local changes, issue = Members.plan(base, {action = "transfer", area = c.area,
                owner = cmd.winner, composition = cmd.composition}, nextState, counters, streams)
            if not changes then return nil, issue end
            finish(c, base, cmd.winner)
            return changes
        end
        finish(c, base)
    else return nil, "wrong-mode" end
    return {}
end

function Conflicts.plan(base, cmd, nextState, counters, streams)
    local prior = base.conflictCursors[cmd.id]
    if not Catalog.id(cmd.id) or cmd.expectedRevision ~= (if prior then prior.revision else 0)
        or cmd.generation ~= (if prior then prior.generation else 0) then return nil, "stale-conflict" end
    local c, changes, reason
    if cmd.op == "start" and not prior then
        c, reason = start(base, cmd, streams)
        if not c then return nil, reason end
        changes = {}
    elseif prior then
        c = table.clone(prior)
        changes, reason = update(c, base, cmd, nextState, counters, streams)
        if not changes then return nil, reason end
        c.revision += 1
    else return nil, "missing-conflict" end
    local captured, issue = Records.capture(c)
    if not captured then return nil, issue end
    local map = table.clone(base.conflictCursors)
    map[c.id] = captured
    nextState.conflictCursors = table.freeze(map)
    return changes
end

function Conflicts.pump(world, budget)
    local processed = {}
    if not Records.integer(budget) or world.suspended then return processed end
    for _ = 1, math.min(budget, 16) do
        local state, selected, earliest, operation = world.state
        local now = state.clock.worldTimeMs
        for id, c in pairs(state.conflictCursors) do
            local time = due(c, now)
            if c.mode == "restoring" and now >= c.deadline and not world.physicalBlocked then time = c.deadline end
            if time and (not earliest or time < earliest or (time == earliest and id < selected)) then
                selected, earliest = id, time
                operation = if c.mode == "restoring" then "timeout" else "interval"
            end
        end
        if not selected then break end
        local ok, issue = world:apply(Conflicts.command(state, selected, operation))
        if not ok then return processed, issue end
        table.insert(processed, selected)
    end
    return processed
end

function Conflicts.transitions(world, events)
    local ids = {}
    for id in pairs(world.state.conflictCursors) do table.insert(ids, id) end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local c = world.state.conflictCursors[id]
        local event = events[c.area]
        local op
        if event == "retire" then
            if c.mode == "live" then op = "exit"
            elseif c.mode == "restoring" or c.cutoff or c.returnMs then op = "leave" end
        elseif event == "activate" and (c.mode == "offscreen" or c.mode == "capturing") then
            op = "return"
        end
        if op then
            local ok, issue = world:apply(Conflicts.command(world.state, id, op, {sustained = true}))
            if not ok and world.report then pcall(world.report, issue) end
        end
    end
end

local function accepting(state, c)
    local site = c and state.records[c.area]
    return site and site.revision == c.areaRevision and (c.mode == "live"
        or (c.mode == "restoring" and state.clock.worldTimeMs < c.deadline))
end

-- A new command revision must never legitimize a ticket from an earlier
-- return attempt. Keep that attempt's generation on the physical ticket.
function Conflicts.returning(state, ticket)
    local c = state.conflictCursors[ticket.conflictId]
    if ticket.sessionId == state.sessionId and accepting(state, c) and c.area == ticket.territoryId
        and c.generation == ticket.conflictGeneration and table.find(c.pending, ticket.memberId) then
        return c
    end
    return nil
end

function Conflicts.restore(world, id, ledger, budget, available, probe)
    local state = world.state
    local c = state.conflictCursors[id]
    if not accepting(state, c) or world.physicalBlocked or world.suspended then
        return {}, {blocked = true}
    end
    local members, issues = {}, {}
    for _, member in ipairs(c.pending) do
        local data = state.records[member].data
        if data.status ~= "eligible" then issues[member] = "ineligible"
        elseif available[member] ~= true then issues[member] = "missing-asset"
        elseif not ledger.bindings[member] then
            local last = c.observations[member]
            table.insert(members, {id = member, model = data.model, lookId = data.lookId,
                savedPosition = last and last.position})
        end
    end
    local site = state.records[c.area].data
    local tickets, reports = ledger:allocate({{def = site, watch = {ready = true}, members = members,
        sessionId = state.sessionId, live = true, conflictId = id, conflictGeneration = c.generation}},
        math.min(budget, 8), probe)
    issues.capacity = reports[c.area]
    return tickets, issues
end

return table.freeze(Conflicts)

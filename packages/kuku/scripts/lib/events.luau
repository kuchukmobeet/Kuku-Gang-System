local Records = require("@/records")
local Catalog = require("@/catalog")
local Storage = require("@/storage")
local Conflicts = require("@/conflicts")
local Graph = require("@/graph")
local Events = {}

function Events.empty()
    return table.freeze({instances = table.freeze({}), seats = table.freeze({}), exclusive = table.freeze({}),
        effects = table.freeze({}), physical = table.freeze({})})
end

local function validateGraph(graph,request,support)
    assert(graph.id==request.definitionId and graph.revision==request.definitionRevision
        and Records.list(graph.steps) and #graph.steps>0 and #graph.steps<=24)
    local used={}
    for id,step in pairs(graph.components) do
        assert(id==step.id and Graph.registry[step.type].revision==step.revision)
        if step.capability then assert(support and support[step.capability]) end
    end
    for _,id in ipairs(graph.steps) do
        assert(graph.components[id] and not used[id])
        used[id]=true
    end
    assert(graph.components[graph.steps[#graph.steps]].type=="completion")
end

function Events.validate(state,support)
    local claims = state.eventClaims
    local states={starting=true,running=true,completing=true,suspended=true}
    local terminal={completed=true,cancelled=true,failed=true}
    for id, e in pairs(claims.instances) do
        local row=state.receipts[e.requestId]
        assert(id == e.id and row.instanceId == id and row.status=="accepted" and state.records[e.area])
        assert(Records.integer(e.index) and e.graph.steps[e.index] and Records.integer(e.generation)
            and Records.integer(e.cursor) and e.cursor<=state.clock.worldTimeMs
            and Records.integer(e.elapsedMs) and Records.integer(e.durationMs) and e.durationMs>0)
        assert((e.terminal and terminal[e.state] and row.settled) or (not e.terminal and states[e.state] and not row.settled))
        validateGraph(e.graph,row.request,support)
        if e.conflictId then assert(state.conflictCursors[e.conflictId].eventId == id) end
        if not e.terminal and e.state ~= "suspended" then
            assert(state.commitments[id] and claims.exclusive[e.key] == id)
            for _, member in ipairs(e.members) do assert(state.records[member].data.claim == id) end
            for _, seat in ipairs(e.seats) do assert(claims.seats[seat] == id) end
        end
    end
    for id in pairs(state.commitments) do assert(claims.instances[id] and not claims.instances[id].terminal) end
    for seat, id in pairs(claims.seats) do assert(state.commitments[id] and table.find(claims.instances[id].seats, seat)) end
    for key,id in pairs(claims.exclusive) do assert(state.commitments[id].key==key and claims.instances[id].key==key) end
    local retired,total,count=state.counters.retiredRequest or 0,state.counters.request or 0,0
    for id, row in pairs(state.receipts) do
        assert(id == row.request.requestId and row.request.worldId == state.worldId)
        local n=row.request.requestSeq
        assert(Records.integer(n) and retired<n and n<=total and id==string.format("request_%04d",n))
        if row.status == "accepted" then assert(claims.instances[row.instanceId].requestId==id)
        elseif row.status=="rejected" then assert(row.settled and not row.instanceId)
        else
            assert(row.status=="queued" or (row.status=="deferred" and Records.integer(row.retryMs)))
            assert(not row.instanceId and not row.settled and state.records[row.request.parameters.territoryId])
            validateGraph(row.graph,row.request,support)
        end
        count+=1
    end
    assert(count==total-retired)
end

local function sequence(prefix, n)
    return prefix .. "_" .. string.format("%04d", n)
end

function Events.command(state, op, id, options)
    local cmd = table.clone(options or {})
    local event = state.eventClaims.instances[id]
    cmd.worldId, cmd.sessionId, cmd.expectedWorldRevision = state.worldId, state.sessionId, state.worldRevision
    cmd.action, cmd.op, cmd.id = "event", op, id
    if event then cmd.generation = event.generation end
    return cmd
end

function Events.request(state, definition, parameters, options)
    local r = table.clone(options or {})
    local n = (state.counters.request or 0) + 1
    r.worldId, r.requestSeq, r.requestId = state.worldId, n, sequence("request", n)
    r.expectedWorldRevision, r.priority = state.worldRevision, r.priority or 0
    r.definitionId, r.definitionRevision, r.parameters = definition.id, definition.revision, parameters
    r.createdAtWorldTimeMs = state.clock.worldTimeMs
    r.expiresAtWorldTimeMs = state.clock.worldTimeMs + (r.ttlMs or 10000)
    return r
end

function Events.submit(world, request, definition)
    local receipt = world.state.receipts[request.requestId]
    if receipt then
        if not Storage.same(receipt.request, request) then return nil, "payload-conflict" end
        return receipt
    end
    local ok, reason = world:apply(Events.command(world.state,"submit",request.requestId,
        {request = request, definition = definition}))
    if not ok then return nil, reason end
    return world.state.receipts[request.requestId]
end

local function transaction(base, nextState)
    local claims = {}
    for key, value in pairs(base.eventClaims) do claims[key] = table.clone(value) end
    return {base = base, nextState = nextState, now = base.clock.worldTimeMs, claims = claims,
        receipts = table.clone(base.receipts), commitments = table.clone(base.commitments), people = {}, edits = {}}
end

local function done(tx)
    for id, data in pairs(tx.people) do
        local row = tx.base.records[id]
        table.insert(tx.edits, {id = id, kind = "resident", expectedRevision = row.revision,
            refs = row.refs, data = table.freeze(data)})
    end
    table.sort(tx.edits,function(a,b) return a.id < b.id end)
    for key, value in pairs(tx.claims) do tx.claims[key] = table.freeze(value) end
    tx.nextState.eventClaims = table.freeze(tx.claims)
    tx.nextState.receipts = table.freeze(tx.receipts)
    tx.nextState.commitments = table.freeze(tx.commitments)
    return tx.edits
end

local function receipt(tx, r, status, reason, instance)
    local row = table.clone(tx.receipts[r.requestId])
    row.status, row.reason, row.instanceId = status, reason, instance
    row.retryMs = if status == "deferred" then math.min(tx.now + 1000, r.expiresAtWorldTimeMs) else nil
    if status == "accepted" or status == "rejected" then row.graph = nil end
    if status == "rejected" then row.settled = true end
    tx.receipts[r.requestId] = table.freeze(row)
end

local function release(tx, event)
    for _, id in ipairs(event.members) do
        local data = tx.people[id] or table.clone(tx.base.records[id].data)
        if data.claim == event.id then data.claim = nil tx.people[id] = data end
    end
    for _, key in ipairs(event.seats) do
        if tx.claims.seats[key] == event.id then tx.claims.seats[key] = nil end
    end
    if tx.claims.exclusive[event.key] == event.id then tx.claims.exclusive[event.key] = nil end
    tx.commitments[event.id] = nil
    local pending = table.clone(tx.nextState.pending)
    pending[event.area] = true
    tx.nextState.pending = table.freeze(pending)
end

local function finish(tx, event, status, reason)
    if event.terminal then return end
    release(tx, event)
    event.state, event.terminal, event.reason = status, true, reason
    event.generation += 1
    event.finishedMs = tx.now
    if status == "completed" then
        local key = event.id .. "/finish/1/1"
        tx.claims.effects[key] = true
        if event.physical then tx.claims.physical[key] = "unconfirmed" end
    end
    local row = table.clone(tx.receipts[event.requestId])
    row.settled = true
    tx.receipts[event.requestId] = table.freeze(row)
    tx.claims.instances[event.id] = table.freeze(event)
    for id, child in pairs(tx.claims.instances) do
        if child.parent == event.id and not child.terminal and child.cancelWithParent and status ~= "completed" then
            finish(tx, table.clone(child), "cancelled", "parent-ended")
        end
    end
end

local function enqueue(tx, cmd, counters, support)
    local r, def = cmd.request, cmd.definition
    if type(r) ~= "table" or type(def) ~= "table" or not Records.integer(r.requestSeq) or r.worldId ~= tx.base.worldId
        or r.requestId ~= sequence("request", r.requestSeq) or r.definitionId ~= def.id
        or r.definitionRevision ~= def.revision or not Records.integer(r.createdAtWorldTimeMs)
        or not Records.integer(r.expiresAtWorldTimeMs) or r.expiresAtWorldTimeMs <= r.createdAtWorldTimeMs
        or r.createdAtWorldTimeMs > tx.now or not Records.integer(r.priority) then return "invalid-request" end
    if r.requestSeq <= (counters.retiredRequest or 0) then return "retired-request" end
    if r.requestSeq ~= (counters.request or 0) + 1 then return "sequence-conflict" end
    if r.expectedWorldRevision ~= tx.base.worldRevision then return "stale-input" end
    if r.requestSeq - (counters.retiredRequest or 0) > 32 then return "queue-full" end
    if r.durationMs ~= nil and (not Records.integer(r.durationMs) or r.durationMs == 0) then return "invalid-duration" end
    if r.members ~= nil then
        if not Records.list(r.members) or #r.members < 1 then return "invalid-roles" end
        local seen = {}
        for _, member in ipairs(r.members) do
            if not Catalog.id(member) or seen[member] then return "duplicate-role" end
            seen[member] = true
        end
    end
    if r.conflict and (type(r.conflict) ~= "table" or not Catalog.id(r.conflict.id)) then return "invalid-conflict" end
    if r.conflict and (r.starting or r.parent) then return "invalid-conflict-lifecycle" end
    if r.seatOrder then
        if not Records.list(r.seatOrder) or not r.parameters.spotId then return "invalid-seat-order" end
        local seen = {}
        for _, seat in ipairs(r.seatOrder) do
            if not Records.integer(seat) or seat < 1 or seen[seat] then return "invalid-seat-order" end
            seen[seat] = true
        end
    end
    local graph, issue = Graph.build(def, r.parameters, support, r.mode or "offscreen")
    if not graph then return issue end
    local site = tx.base.records[r.parameters.territoryId]
    if not site or site.kind ~= "territory" then return "missing-territory" end
    counters.request = r.requestSeq
    tx.receipts[r.requestId] = table.freeze({request = r, graph = graph, status = "queued", siteRevision = site.revision})
end

function Events.fighting(state,member)
    for _,c in pairs(state.conflictCursors) do
        if c.mode~="resolved" and table.find(c.members,member) then return true end
    end
    return false
end

local function acquire(tx, event, preempt)
    local claims = tx.claims
    if claims.exclusive[event.key] and claims.exclusive[event.key] ~= preempt then return "exclusive-busy" end
    for _, id in ipairs(event.members) do
        local row = tx.base.records[id]
        if not row or row.kind ~= "resident" or row.data.status ~= "eligible" or row.data.factionId ~= event.faction
            or row.data.homeTerritoryId ~= event.area then return "unavailable-member" end
        if Events.fighting(tx.base,id) or row.data.claim and row.data.claim ~= preempt then return "busy-member" end
    end
    for _, key in ipairs(event.seats) do
        if claims.seats[key] and claims.seats[key] ~= preempt then return "seat-busy" end
    end
    if preempt then
        local prior = claims.instances[preempt]
        if not prior or not prior.graph.interruptible or prior.state ~= "running" or prior.conflictId then
            return "protected-event"
        end
        local old = table.clone(prior)
        old.elapsedMs += tx.now - old.cursor
        old.state, old.generation = "suspended", old.generation + 1
        release(tx, old)
        claims.instances[preempt] = table.freeze(old)
    end
    for _, id in ipairs(event.members) do
        local data = tx.people[id] or table.clone(tx.base.records[id].data)
        data.claim = event.id
        tx.people[id] = data
    end
    for _, key in ipairs(event.seats) do claims.seats[key] = event.id end
    claims.exclusive[event.key] = event.id
    tx.commitments[event.id] = table.freeze({factionId = event.faction, key = event.key, sinceMs = tx.now,
        score = event.score, requestId = event.requestId})
end

local function admit(tx, id, counters, streams)
    local row = tx.receipts[id]
    if not row or (row.status ~= "queued" and row.status ~= "deferred") then return "not-queued" end
    local r, base = row.request, tx.base
    if tx.now >= r.expiresAtWorldTimeMs then receipt(tx,r,"rejected","expired") return end
    if row.retryMs and row.retryMs > tx.now then return "retry-later" end
    local p = r.parameters
    local site = base.records[p.territoryId]
    if not site or row.siteRevision ~= site.revision or (not r.conflict and base.owners[site.id] ~= p.factionId) then
        receipt(tx,r,"rejected","stale-territory") return
    end
    local eventId, seats, members = sequence("event",r.requestSeq), {}, {}
    local spot
    if p.spotId then
        for _, candidate in ipairs(site.data.activitySpots) do
            if candidate.id == p.spotId then spot = candidate end
        end
        if not spot then receipt(tx,r,"rejected","missing-spot") return end
        if spot.objectId then receipt(tx,r,"deferred","object-unverified") return end
    end
    local needed = if spot and spot.requiresPartner then 2 else 1
    if r.members then
        if #r.members < needed then receipt(tx,r,"rejected","invalid-roles") return end
        for _, member in ipairs(r.members) do
            if not Catalog.id(member) or table.find(members,member) then return "duplicate-role" end
            table.insert(members,member)
        end
    else
        for member, entry in pairs(base.records) do
            if entry.kind == "resident" and entry.data.factionId == p.factionId and entry.data.homeTerritoryId == site.id
                and entry.data.status == "eligible" and not entry.data.claim and not Events.fighting(base,member)
                then table.insert(members, member) end
        end
        table.sort(members)
        while #members > needed do table.remove(members) end
        if #members < needed then receipt(tx,r,"deferred","no-members") return end
    end
    if spot then
        if r.seatOrder and #r.seatOrder ~= #members then receipt(tx,r,"rejected","invalid-seat-count") return end
        for index = 1, #members do
            local seat = if r.seatOrder then r.seatOrder[index] else index
            if not spot.slots[seat] then receipt(tx,r,"rejected","no-seat") return end
            table.insert(seats, site.id .. "/" .. spot.id .. "/" .. seat)
        end
    end
    local depth = 0
    if r.parent then
        local parent, count = tx.claims.instances[r.parent], 0
        for _, item in pairs(tx.claims.instances) do if item.parent == r.parent then count += 1 end end
        if not parent or parent.terminal or count >= 4 or parent.depth >= 2 then
            receipt(tx,r,"rejected","child-limit") return
        end
        depth = parent.depth + 1
    end
    local event = {id = eventId, requestId = id, graph = row.graph, members = table.freeze(members),
        seats = table.freeze(seats), key = r.key or eventId, area = site.id, faction = p.factionId,
        state = if r.starting then "starting" else "running", generation = 1, cursor = tx.now,
        durationMs = r.durationMs or 30000, elapsedMs = 0, index = 1, score = r.score, physical = r.physical,
        depth = depth, parent = r.parent, cancelWithParent = r.cancelWithParent ~= false}
    local issue = acquire(tx,event,r.preempt)
    if issue then
        receipt(tx,r,if issue == "protected-event" then "rejected" else "deferred",issue)
        return
    end
    if r.conflict then
        local start = Conflicts.command(base, r.conflict.id, "start", {area = event.area, eventId = eventId,
            factions = r.conflict.factions, members = event.members, profile = r.conflict.profile})
        local changes, problem = Conflicts.plan(base,start,tx.nextState,counters,streams)
        if not changes then
            tx.people, tx.claims, tx.commitments = {}, transaction(base,tx.nextState).claims, table.clone(base.commitments)
            tx.nextState.pending = base.pending
            receipt(tx,r,"rejected",problem)
            return
        end
        event.conflictId = r.conflict.id
    end
    tx.claims.effects[eventId .. "/reserve/1/1"] = true
    tx.claims.instances[eventId] = table.freeze(event)
    receipt(tx,r,"accepted",nil,eventId)
end

local function execute(tx, cmd)
    local original = tx.claims.instances[cmd.id]
    if not original or original.terminal then return "terminal-or-missing" end
    if original.generation ~= cmd.generation then return "stale-generation" end
    local e, op = table.clone(original), cmd.op
    if op == "join" and e.conflictId and e.state == "running" then
        local map = table.clone(tx.base.conflictCursors)
        local c = table.clone(map[e.conflictId])
        if c.mode == "resolved" or table.find(c.factions,cmd.faction) then return "invalid-join" end
        local list = table.clone(c.factions)
        table.insert(list,cmd.faction)
        c.factions, c.revision = table.freeze(list), c.revision + 1
        if not Conflicts.valid(tx.base,c) then return "invalid-join" end
        map[c.id] = table.freeze(c)
        tx.nextState.conflictCursors = table.freeze(map)
    elseif op == "replace" then
        local graph, issue = Graph.replace(e.graph,e.index,cmd.step)
        if not graph then return issue end
        e.graph = graph
    elseif op == "cancel" and not e.conflictId then
        finish(tx,e,"cancelled","cancelled") return
    elseif op == "resume" and e.state == "suspended" then
        local site = tx.base.records[e.area]
        if not site or site.revision ~= tx.receipts[e.requestId].siteRevision
            or tx.base.owners[e.area] ~= e.faction then return "resume-invalid" end
        local issue = acquire(tx,e)
        if issue then return issue end
        e.state, e.cursor = "running", tx.now
    elseif op == "ready" and e.state == "starting" then
        e.state, e.cursor = "running", tx.now
    elseif op == "progress" and not e.conflictId then
        if e.state == "starting" then
            if tx.now - e.cursor < 5000 then return "not-due" end
            finish(tx,e,"failed","startup-timeout") return
        elseif e.state == "completing" then
            finish(tx,e,"completed") return
        elseif e.state ~= "running" then return "not-running" end
        local ids = e.graph.steps
        while e.index < #ids do
            local step = e.graph.components[ids[e.index]]
            if step.type == "parallel" and not Graph.join(step,cmd.finished or {}) then break end
            if step.type == "timed_activity" or step.type == "progress" then
                e.elapsedMs = math.min(e.durationMs,e.elapsedMs + tx.now - e.cursor)
                e.cursor = tx.now
                if e.elapsedMs < e.durationMs then break end
            end
            if step.type == "effect" then tx.claims.effects[e.id .. "/" .. step.id .. "/1/1"] = true end
            e.index += 1
        end
        if e.index == #ids then e.state = "completing" end
    else return "invalid-transition" end
    e.generation += 1
    tx.claims.instances[e.id] = table.freeze(e)
end

function Events.plan(base, cmd, nextState, counters, streams, support)
    local tx, issue = transaction(base,nextState)
    if cmd.op == "submit" then issue = enqueue(tx,cmd,counters,support)
    elseif cmd.op == "admit" then issue = admit(tx,cmd.id,counters,streams)
    elseif cmd.op == "compact" then
        if not Records.integer(cmd.through) then return nil, "invalid-watermark" end
        local n = counters.retiredRequest or 0
        while n < (counters.request or 0) and n < cmd.through do
            local key = sequence("request",n+1)
            local r = tx.receipts[key]
            if not r or not r.settled or (r.instanceId and tx.commitments[r.instanceId]) then break end
            if r.instanceId and (tx.claims.physical[r.instanceId .. "/finish/1/1"] or
                tx.claims.instances[r.instanceId].conflictId) then break end
            if r.instanceId then
                tx.claims.instances[r.instanceId] = nil
                for effect in pairs(tx.claims.effects) do
                    if effect:sub(1,#r.instanceId+1) == r.instanceId .. "/" then tx.claims.effects[effect] = nil end
                end
            end
            tx.receipts[key] = nil
            n += 1
        end
        counters.retiredRequest = n
    elseif cmd.op == "confirm-effect" then
        if not tx.claims.physical[cmd.id] or cmd.confirmed ~= true then return nil, "unconfirmed-effect" end
        tx.claims.physical[cmd.id] = nil
    else issue = execute(tx,cmd) end
    if issue then return nil, issue end
    return done(tx)
end

function Events.closeConflict(base, nextState, c)
    local tx = transaction(base,nextState)
    local event = tx.claims.instances[c.eventId]
    if not event or event.conflictId ~= c.id then return nil, "missing-link" end
    finish(tx,table.clone(event),"completed")
    return done(tx)
end

function Events.pump(world, budget)
    local now, queue, count = world.state.clock.worldTimeMs, {}, 0
    for key, row in pairs(world.state.receipts) do
        if row.status == "queued" or (row.status == "deferred" and now >= row.retryMs) then
            table.insert(queue, row.request)
        end
    end
    table.sort(queue,function(a,b)
        if a.priority == b.priority then return a.requestSeq < b.requestSeq end
        return a.priority > b.priority
    end)
    for _, r in ipairs(queue) do
        if count >= budget then break end
        local ok, reason = world:apply(Events.command(world.state,"admit",r.requestId))
        if not ok then return count, reason end
        count += 1
    end
    local ids = {}
    for id, e in pairs(world.state.eventClaims.instances) do
        if not e.terminal and not e.conflictId and e.state ~= "suspended"
            and (e.state == "completing" or (e.state == "starting" and now >= e.cursor + 5000)
                or (e.state == "running" and e.cursor < now)) then table.insert(ids,id) end
    end
    table.sort(ids)
    for _, id in ipairs(ids) do
        if count >= budget then break end
        local ok, reason = world:apply(Events.command(world.state,"progress",id))
        if not ok then return count, reason end
        count += 1
    end
    return count
end

return Events

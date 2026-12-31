-- Territory-local scheduling. Call once per advancing world time with the
-- complete set of observed object types and explicitly supported activities.
-- Never create, retire or adopt a ped here.
local Members = require("@/members")
local Records = require("@/records")
local Sources = require("@/sources")
local Daily = {}
Daily.__index = Daily

function Daily.new(routines, seed)
    return setmetatable({r = routines, random = Sources.streams(seed).selection, rest = {}, solo = {},
        stopped = {}, cursor = nil}, Daily)
end

local function eligible(self, state, limit)
    local r, allowed = self.r, {}
    local ledger = r.field.tracker.ledger
    local unavailable = {}
    for _, c in pairs(state.conflictCursors) do
        if c.mode ~= "resolved" then
            for _, id in ipairs(c.members) do unavailable[id] = true end
        end
    end
    local order = {}
    for _, member in ipairs(Members.report(state, r.def.id).roster) do
        local b = ledger.bindings[member.id]
        if b and b.status == "active" and not unavailable[member.id] and not b.ticket.preview
            and b.ticket.territoryId == r.def.id and b.ticket.sessionId == state.sessionId then
            table.insert(order, b.ticket)
        end
    end
    table.sort(order, function(a,b) return a.memberId < b.memberId end)
    while #order > limit do table.remove(order) end
    for _, t in ipairs(order) do allowed[t] = true end
    return order, allowed
end

local function free(self, t)
    if self.r.busy[t] or (self.rest[t] or 0) > self.r.now then return false end
    local sample = self.r.field:read(t, "sense")
    return type(sample) == "table" and sample.task == false and sample.interrupted == false
end

local function choose(self, input, t, peer)
    local r, total, options = self.r, 0, {}
    for _, spot in ipairs(r.def.activitySpots) do
        local pair = spot.requiresPartner
        if spot.weight > 0 and input.activities and input.activities[spot.type] == true
            and not (self.solo[t] and spot.objectId)
            and (not pair or (peer and not self.solo[t] and not self.solo[peer]))
            and r:available(spot.id, if pair then 2 else 1) then
            total += spot.weight
            table.insert(options, {spot = spot, upper = total})
        end
    end
    if total <= 0 or total == math.huge then return nil end
    local draw
    self.random, draw = Sources.draw(self.random)
    for _, option in ipairs(options) do
        if draw * total < option.upper then return option.spot end
    end
end

local function start(self, input, order, i, used)
    local r, t = self.r, order[i]
    if not free(self, t) then return nil end
    local peer
    for _, spot in ipairs(r.def.activitySpots) do
        if not self.solo[t] and spot.requiresPartner and spot.weight > 0
            and input.activities and input.activities[spot.type] == true and r:available(spot.id, 2) then
            for k = 1, #order - 1 do
                local other = order[(i+k-1) % #order + 1]
                if not used[other] and not self.solo[other] and free(self, other) then peer = other break end
            end
            break
        end
    end
    local spot = choose(self, input, t, peer)
    local job
    if spot then
        job = r:start(if spot.requiresPartner then {t, peer} else {t}, spot.id)
    elseif input.movement == true and not self.stopped[t] then
        job = r:start({t})
        -- Reconsider available seats after the pause at each wander target.
        if job and r.def.roaming.mode == "bounded_wander" then job.singleTrip = true end
    end
    if job then self.solo[t] = nil end
    return job
end

local function supported(job, input)
    if job.spot then return input.activities and input.activities[job.spot.type] == true end
    return input.movement == true
end

local function stopAll(r)
    local pending = {}
    for _, job in pairs(r.busy) do pending[job] = true end
    for job in pairs(pending) do r:cancel(job) end
end

-- The budget limits normal jobs (a pair costs one job). Cleanup takes
-- precedence even when the normal budget is zero.
function Daily:tick(input, budget)
    assert(Records.integer(budget) and budget <= 8)
    local r = self.r
    local tracker = r.field.tracker
    local state = tracker.world.state
    local now = state.clock.worldTimeMs
    local site = state.records[r.def.id]
    if self.closed then return {status = "closed", jobs = 0} end
    if not tracker:current() or not site or site.kind ~= "territory"
        or site.revision ~= r.def.revision or state.owners[r.def.id] ~= r.def.factionId then
        self.closed = true
        stopAll(r)
        return {status = "closed", jobs = 0}
    end
    if input.playing ~= true or (self.last and now <= self.last) then return {status = "waiting", jobs = 0} end
    self.last = now
    local status, limit, profile = r:observe(now, input.position, input.minute,
        input.weather, input.weatherVerified, input.interior)
    local result = {status = status, profile = profile, target = limit, jobs = 0, cancelled = 0}
    if status == "retire" then
        self.rest, self.solo, self.stopped, self.cursor = {}, {}, {}, nil
        r.seats.present = {}
    end
    if not r.watch.ready then return result end
    if r.def.population.composition or state.mappings[r.def.id] then
        result.profile, result.target = "fixed-composition", r.def.population.target
    end
    for id in pairs(r.seats.objects) do r.seats:observe(id, input.objects and input.objects[id], tracker.epoch) end
    local order, allowed = eligible(self, state, result.target)
    for _, map in ipairs({self.rest, self.solo, self.stopped}) do
        for t in pairs(map) do if not allowed[t] then map[t] = nil end end
    end
    local cancel, used = {}, {}
    for t, job in pairs(r.busy) do
        if not allowed[t] or not supported(job, input) or (job.claim and not r.seats.claims[job.claim]) then
            cancel[job] = true
        end
    end
    for job in pairs(cancel) do
        r:cancel(job)
        result.cancelled += 1
        for _, actor in ipairs(job.actors) do
            local t = actor.ticket
            used[t] = true
            if allowed[t] and job.spot and job.spot.fallback == "solo" then self.solo[t] = true end
        end
    end
    local first = 1
    for i,t in ipairs(order) do
        if not self.cursor or t.memberId > self.cursor then first = i break end
    end
    for k=0,#order-1 do
        if result.jobs >= budget then break end
        local i = (first+k-1) % #order + 1
        local t = order[i]
        if used[t] then continue end
        local job = r.busy[t] or start(self, input, order, i, used)
        used[t] = true
        self.cursor = t.memberId
        if not job then continue end
        result.jobs += 1
        local outcome = r:step(job)
        for _, actor in ipairs(job.actors) do
            local ticket = actor.ticket
            used[ticket] = true
            if not job.done then continue end
            if (outcome == "complete" or outcome == "exhausted") and not job.spot and not job.singleTrip then
                self.stopped[ticket] = true
            end
            if job.spot and job.spot.fallback == "solo" and outcome ~= "complete" then self.solo[ticket] = true end
            if outcome ~= "complete" then self.rest[ticket] = now + 5000 end
        end
    end
    return result
end

return table.freeze(Daily)

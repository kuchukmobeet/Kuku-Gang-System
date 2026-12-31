-- One controller per compiled territory and physical session. Only world
-- time advances deadlines. The adapter supplies observations and task tokens.
local Activities = require("@/activities")
local Fixtures = require("@/fixtures")
local G = require("@/geometry")
local Records = require("@/records")
local Sources = require("@/sources")
local Routines = {}
Routines.__index = Routines

function Routines.new(field, def, seed)
    local self = setmetatable({field = field, def = def, seats = Activities.new(def),
        watch = {}, busy = {}, cooldown = {}, random = Sources.streams(seed).timing}, Routines)
    for _, route in ipairs(def.routes) do
        if route.id == def.roaming.routeId then self.route = route end
    end
    return self
end

local function draw(self)
    local value
    self.random, value = Sources.draw(self.random)
    return value
end

local function duration(self, range)
    return math.ceil(1000 * (range[1] + draw(self) * (range[2] - range[1])))
end

local function sense(self, actor)
    local sample = self.field:read(actor.ticket, "sense")
    if type(sample) ~= "table" or not G.point(sample.position) or sample.interrupted ~= false
        or sample.task ~= (actor.task or false) then return nil end
    return sample
end

local function clear(self, actor)
    if not actor.task then return true end
    local token = actor.task
    actor.task = nil
    -- The adapter must compare again at dispatch and never clear other tasks.
    return self.field:perform(actor.ticket, "stopTask", token)
end

local function finish(self, job, reason)
    if job.done then return job.done end
    job.done = reason
    for _, actor in ipairs(job.actors) do
        self.busy[actor.ticket] = nil
        if actor.task then
            local current = self.field:read(actor.ticket, "sense")
            if type(current) == "table" and current.task == actor.task then clear(self, actor) end
        end
    end
    if job.claim then
        self.seats:release(job.claim)
        self.cooldown[job.spot.id] = self.now + job.spot.cooldownSeconds * 1000
    end
    return reason
end

function Routines:observe(now, position, minute, weather, verified, interior)
    local status = G.observe(self.watch, self.def, position, now, interior)
    if status == "unknown" then return status end
    self.now = now
    if status == "retire" then
        for _, job in pairs(self.busy) do finish(self, job, "retired") end
    end
    local count, profile = Activities.target(self.watch, self.def, now, minute, weather, verified)
    return status, count, profile
end

function Routines:cancel(job)
    if job.done or self.busy[job.actors[1].ticket] ~= job then return false end
    finish(self, job, "cancelled")
    return true
end

local function choose(self, job)
    local roam = self.def.roaming
    if roam.mode == "route" then
        job.point = self.route.points[job.index]
    else
        local center = roam.center or self.def.boundary.center
        local radius, angle = roam.radius * math.sqrt(draw(self)), draw(self) * 2 * math.pi
        job.point = {position = {center[1] + radius * math.cos(angle), center[2] + radius * math.sin(angle), center[3]}}
    end
    job.phase, job.retries = "move", 0
end

function Routines:available(spotId, count)
    if not self.watch.ready then return false, "inactive" end
    if self.now < (self.cooldown[spotId] or 0) then return false, "cooldown" end
    local claim, issue = self.seats:available(spotId, count)
    if not claim then return false, issue end
    for i, slot in ipairs(claim.slots) do
        if slot.unaligned or (i == 2 and G.distance(slot.position, claim.slots[1].position) < 0.8) then
            return false, "unsafe-slots"
        end
    end
    return true
end

function Routines:start(tickets, spotId)
    if not self.watch.ready or not Records.list(tickets) or #tickets < 1 or #tickets > 2 then return nil, "inactive" end
    local job = {actors = {}, index = 1, direction = 1, retries = 0}
    for i, ticket in ipairs(tickets) do
        local actor = {ticket = ticket}
        if self.busy[ticket] or ticket.territoryId ~= self.def.id or (i == 2 and ticket == tickets[1])
            or not sense(self, actor) then return nil, "unavailable" end
        table.insert(job.actors, actor)
    end
    if spotId then
        local ready, issue = self:available(spotId, #tickets)
        if not ready then return nil, issue end
        local claim
        claim, issue = self.seats:reserve(spotId, #tickets)
        if not claim then return nil, issue end
        job.claim, job.spot, job.phase = claim, self.seats.spots[spotId], "approach"
        if claim.fixture then self.seats.users[claim] = job.actors[1] end
    else
        if #tickets ~= 1 or self.def.roaming.mode == "stationary" then return nil, "no-route" end
        choose(self, job)
    end
    for _, actor in ipairs(job.actors) do self.busy[actor.ticket] = job end
    return job
end

local function advance(self, job)
    if job.phase == "move" then
        local wait = job.point.waitSeconds
        job.untilMs = self.now + (if wait then wait * 1000 else duration(self, self.def.roaming.pauseSeconds))
        job.phase = "dwell"
    elseif job.phase == "dwell" then
        if job.singleTrip then return finish(self, job, "complete") end
        if self.def.roaming.mode == "route" then
            local route = self.route
            local index = job.index + job.direction
            if not route.points[index] then
                if route.style == "stop" then return finish(self, job, "complete") end
                if route.style == "reverse" then job.direction *= -1 end
                index = if route.style == "loop" then 1 else job.index + job.direction
            end
            job.index = index
        end
        choose(self, job)
    elseif job.phase == "approach" then
        job.phase, job.retries = "align", 0
    elseif job.phase == "align" then
        job.phase = "perform"
    else
        return finish(self, job, "complete")
    end
    return job.phase
end

local function retry(self, job)
    if job.retries >= 2 then return finish(self, job, "exhausted") end
    for _, actor in ipairs(job.actors) do
        if not clear(self, actor) then return finish(self, job, "stop-failed") end
    end
    job.retries += 1
    job.retryAt = self.now + job.retries * 1000
    return "backoff"
end

function Routines:step(job)
    if job.done then return job.done end
    if self.busy[job.actors[1].ticket] ~= job then return "stale" end
    if not self.watch.ready then return "waiting" end
    if job.claim and not self.seats.claims[job.claim] then
        return finish(self, job, job.spot.fallback)
    end
    for _, actor in ipairs(job.actors) do
        actor.sample = sense(self, actor)
        if not actor.sample then return finish(self, job, "interrupted") end
    end
    if job.phase == "dwell" then
        if self.now < job.untilMs then return "dwell" end
        return advance(self, job)
    end
    if job.retryAt and self.now < job.retryAt then return "backoff" end
    -- A route adapter may already know the next path is occupied. Consume
    -- the same retry budget without issuing a move into a known obstruction.
    if job.phase == "move" and job.actors[1].sample.blocked == true then
        return retry(self, job)
    end
    local complete, performing = true, job.phase == "perform"
    local fixture = job.claim and job.claim.fixture
    local observed = fixture and self.seats.samples[job.claim.objectId]
    -- Validate both actors before starting either half of a shared activity.
    if performing then
        for i, actor in ipairs(job.actors) do
            local p, target = actor.sample.position, job.claim.slots[i].position
            if G.distance(p, target) > 0.35 or math.abs(p[3] - target[3]) > 0.35
                or actor.sample.facing ~= true then return finish(self, job, "misaligned") end
        end
    end
    for i, actor in ipairs(job.actors) do
        local slot = job.claim and job.claim.slots[i]
        local point = slot or job.point
        local target = if job.phase == "approach" then slot.approach else point.position
        local sample = actor.sample
        local distance = math.max(G.distance(sample.position, target), math.abs(sample.position[3] - target[3]))
        if not actor.task then
            local peer = job.claim and job.claim.slots[3-i]
            if performing and fixture and not Fixtures.free(self.field, actor.ticket,
                self.seats.objects[job.claim.objectId], observed, slot) then
                return finish(self, job, job.spot.fallback)
            end
            local task = table.freeze({phase = job.phase, position = target,
                heading = if job.phase ~= "approach" then point.headingRadians else nil,
                face = if peer and job.phase ~= "approach" then peer.position else nil,
                activity = if performing then job.spot.type else nil,
                fixture = if performing then observed else nil,
                objectId = if performing then job.spot.objectId else nil})
            local operation = if task.fixture then "useFixture" else "task"
            if not self.field:perform(actor.ticket, operation, task) then return finish(self, job, "refused") end
            actor.task, actor.best, actor.deadline = task, distance, self.now + 5000
            if task.fixture then actor.deadline = self.now + 8000
            elseif performing and i == 1 then job.untilMs = self.now + duration(self, job.spot.durationSeconds) end
            complete = false
        elseif performing then
            if fixture then
                if not Fixtures.using(observed, actor) then
                    if job.untilMs or self.now >= actor.deadline then return finish(self, job, job.spot.fallback) end
                    return "starting"
                end
                if not job.untilMs then
                    if self.now >= actor.deadline then return finish(self, job, job.spot.fallback) end
                    actor.usingFixture = true
                    job.untilMs = self.now + duration(self, job.spot.durationSeconds)
                end
            end
            if self.now < job.untilMs then complete = false end
        elseif distance > 0.35 or (job.phase == "align"
            and (sample.facing ~= true or sample.facingTask ~= actor.task)) then
            if distance < actor.best - 0.2 then actor.best, actor.deadline = distance, self.now + 5000 end
            if sample.blocked == true or self.now >= actor.deadline then return retry(self, job) end
            complete = false
        end
    end
    if not complete then return job.phase end
    for _, actor in ipairs(job.actors) do
        if not clear(self, actor) then return finish(self, job, "stop-failed") end
    end
    return advance(self, job)
end

return table.freeze(Routines)

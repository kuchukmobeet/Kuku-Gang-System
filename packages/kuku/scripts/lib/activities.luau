local G = require("@/geometry")
local Records = require("@/records")
local Catalog = require("@/catalog")
local Fixtures = require("@/fixtures")
local Activities = {}
Activities.__index = Activities

local function range(r)
    return Records.list(r) and #r == 2 and G.nonnegative(r[1]) and G.finite(r[2]) and r[1] <= r[2]
end

local function optionalHeading(point)
    return point.headingRadians == nil or G.heading(point.headingRadians)
end

local function movement(d, anchors)
    local routes, b = {}, d.boundary
    if not Records.list(d.routes) then return "invalid-routes" end
    for _, route in ipairs(d.routes) do
        if type(route) ~= "table" or not Catalog.id(route.id) or routes[route.id] then return "invalid-route-id" end
        if route.style ~= "loop" and route.style ~= "reverse" and route.style ~= "stop" then return "invalid-endpoint" end
        if not Records.list(route.points) or #route.points < 2 then return "invalid-points" end
        for _, point in ipairs(route.points) do
            if type(point) ~= "table" or not G.inside(b, point.position) or not optionalHeading(point)
                or (point.waitSeconds ~= nil and not G.nonnegative(point.waitSeconds)) then return "invalid-waypoint" end
            if point.reachable == false then return "unreachable-waypoint" end
        end
        routes[route.id] = route
    end
    if type(d.roaming) ~= "table" then return "invalid-roaming" end
    local roam = table.clone(d.roaming)
    if not range(roam.pauseSeconds) then return "invalid-pause" end
    if roam.mode == "bounded_wander" then
        local center = roam.center or b.center
        if not G.inside(b, center) or not G.finite(roam.radius) or roam.radius <= 0
            or G.distance(center, b.center) + roam.radius > b.radius then return "invalid-roaming-bounds" end
    elseif roam.mode == "route" then
        if not routes[roam.routeId] then return "missing-route" end
    elseif roam.mode ~= "stationary" then
        return "invalid-roaming"
    end
    if roam.returnPolicy == nil then roam.returnPolicy = "stay_inside" end
    if roam.returnPolicy == "return_anchor" or roam.returnPolicy == "allow_access" then
        local anchor = anchors[roam.anchorId]
        if not anchor or anchor.enabled == false or (roam.returnPolicy == "allow_access" and anchor.access ~= "external") then
            return "missing-return-anchor"
        end
    elseif roam.returnPolicy ~= "stay_inside" then return "invalid-return" end
    d.roaming = roam
end

local function objects(d)
    if not Records.list(d.objects) then return nil, "invalid-objects" end
    local byId = {}
    for _, object in ipairs(d.objects) do
        if type(object) ~= "table" or not Catalog.id(object.id) or byId[object.id]
            or not G.inside(d.boundary, object.position) then return nil, "invalid-object" end
        if object.kind == "existing" then
            if not Catalog.id(object.expectedType) then return nil, "missing-object-type" end
            if object.fixture ~= nil and not Fixtures.valid(object.fixture) then return nil, "invalid-fixture" end
        elseif object.kind == "decoration" then
            if object.fixture ~= nil then return nil, "invalid-fixture" end
            if not Catalog.id(object.model) or not G.heading(object.headingRadians)
                or not G.nonnegative(object.visibilityDistance) then return nil, "invalid-decoration" end
        else
            return nil, "invalid-object-kind"
        end
        byId[object.id] = object
    end
    return byId
end

local function slots(spot, boundary)
    -- Unaligned slots are logical seats. A live transform must be authored later.
    if spot.slots == nil then
        spot.slots = {}
        for n = 1, spot.capacity do table.insert(spot.slots, {id = "slot_" .. n, unaligned = true}) end
    end
    if not Records.list(spot.slots) or #spot.slots ~= spot.capacity then return "invalid-slot-count" end
    local seen = {}
    for _, slot in ipairs(spot.slots) do
        if type(slot) ~= "table" or not Catalog.id(slot.id) or seen[slot.id] then return "invalid-slot-id" end
        seen[slot.id] = true
        if slot.unaligned == true then
            if slot.position or slot.approach or slot.headingRadians then return "partial-alignment" end
        elseif not G.inside(boundary, slot.position) or not G.inside(boundary, slot.approach)
            or not G.heading(slot.headingRadians) then return "invalid-slot-transform" end
    end
end

local function spots(d, anchors)
    local byId, result = {}, {}
    local byObject, reason = objects(d)
    if not byObject then return reason end
    if not Records.list(d.activitySpots) then return "invalid-spots" end
    for _, raw in ipairs(d.activitySpots) do
        if type(raw) ~= "table" or not Catalog.id(raw.id) or byId[raw.id] or anchors[raw.id]
            or not Catalog.id(raw.type) then return "invalid-spot-id" end
        local spot = table.clone(raw)
        if not G.inside(d.boundary, spot.position) or not optionalHeading(spot) then return "invalid-spot-position" end
        if not Records.integer(spot.capacity) or spot.capacity == 0 or spot.capacity > 32
            or not G.nonnegative(spot.weight) then return "invalid-spot-capacity" end
        if spot.cooldownSeconds == nil then spot.cooldownSeconds = 0 end
        if not range(spot.durationSeconds) or spot.durationSeconds[1] <= 0
            or not G.nonnegative(spot.cooldownSeconds) then return "invalid-duration" end
        if spot.requiresPartner == nil then spot.requiresPartner = spot.type == "conversation" end
        if type(spot.requiresPartner) ~= "boolean" or (spot.requiresPartner and spot.capacity < 2)
            or (spot.type == "conversation" and not spot.requiresPartner) then return "invalid-partners" end
        if spot.fallback == nil then spot.fallback = "skip" end
        if spot.fallback ~= "skip" and spot.fallback ~= "solo" then return "invalid-fallback" end
        if spot.objectId ~= nil and not byObject[spot.objectId] then return "missing-object" end
        local issue = slots(spot, d.boundary)
        if issue then return issue end
        local object = byObject[spot.objectId]
        if object and object.fixture and (spot.capacity ~= 1 or spot.slots[1].unaligned) then
            return "invalid-fixture-slot"
        end
        byId[spot.id] = spot
        table.insert(result, spot)
    end
    d.activitySpots = result
end

local function minute(value)
    return Records.integer(value) and value < 1440
end

local function covers(window, time)
    if window.startMinute < window.endMinute then return time >= window.startMinute and time < window.endMinute end
    return time >= window.startMinute or time < window.endMinute
end

local function schedules(d)
    if not Records.list(d.windows) then return "invalid-windows" end
    for index, w in ipairs(d.windows) do
        if type(w) ~= "table" or not minute(w.startMinute) or not minute(w.endMinute)
            or w.startMinute == w.endMinute or not Catalog.id(w.profile)
            or (w.weather ~= nil and not Catalog.id(w.weather)) then return "invalid-window" end
        if not Records.integer(w.target) or w.target < (d.population.min or 0)
            or w.target > d.population.max then return "invalid-window-target" end
        for i = 1, index - 1 do
            local other = d.windows[i]
            if covers(other, w.startMinute) or covers(w, other.startMinute) then return "overlapping-windows" end
        end
    end
end

function Activities.prepare(draft)
    local d = table.clone(draft)
    for _, key in ipairs({"objects", "activitySpots", "routes", "windows"}) do
        if d[key] == nil then d[key] = {} end
    end
    local anchors = {}
    for _, anchor in ipairs(d.spawnAnchors) do anchors[anchor.id] = anchor end
    local issue = movement(d, anchors) or spots(d, anchors) or schedules(d)
    if issue then return nil, issue end
    return d
end

function Activities.profile(def, time, weather, verified)
    if minute(time) then
        for _, w in ipairs(def.windows) do
            if covers(w, time) and (not w.weather or (verified == true and weather == w.weather)) then
                return w.profile, w.target
            end
        end
    end
    return "all_day", def.population.target
end

-- One member per elapsed second at most. Never bank idle time for a new profile.
function Activities.target(watch, def, nowMs, time, weather, verified)
    local profile, desired = Activities.profile(def, time, weather, verified)
    if watch.revision ~= def.revision then
        watch.revision, watch.target, watch.desired = def.revision, def.population.target, nil
    end
    if watch.desired ~= desired or not watch.ready then
        watch.desired, watch.changedMs = desired, nowMs
    end
    local steps = math.floor((nowMs - watch.changedMs) / 1000)
    if steps > 0 then
        watch.target += math.clamp(desired - watch.target, -steps, steps)
        watch.changedMs += steps * 1000
    end
    return watch.target, profile
end

-- Slot claims are scoped to one compiled site. Never own or delete existing objects.
function Activities.new(def)
    local self = setmetatable({def = def, objects = {}, spots = {}, present = {}, occupied = {}, claims = {},
        samples = {}, frames = {}, users = {}}, Activities)
    for _, object in ipairs(def.objects) do self.objects[object.id] = object end
    for _, spot in ipairs(def.activitySpots) do self.spots[spot.id] = spot end
    return self
end

function Activities:release(token)
    if not self.claims[token] then return false end
    for _, key in ipairs(token.keys) do self.occupied[key] = nil end
    -- An observation made while a member was using the fixture cannot
    -- authorize another reservation, including under a different spot ID.
    if token.fixture then
        for id, sample in pairs(self.samples) do
            if sample.identity == token.fixture.identity or sample.point == token.fixture.point then
                self.samples[id], self.present[id] = nil, false
            end
        end
    end
    self.claims[token] = nil
    self.users[token] = nil
    return true
end

function Activities:observe(id, observedType, epoch)
    local object = self.objects[id]
    if not object or object.kind ~= "existing" then return false end
    if object.fixture then
        local sample = Fixtures.read(object, observedType, epoch)
        if sample and sample.frame <= (self.frames[id] or -1) then sample = nil end
        if sample then
            self.frames[id] = sample.frame
            local reserved = self.occupied["object/" .. id]
            local actor = self.users[reserved]
            if reserved and (not Fixtures.matches(sample, reserved.fixture)
                or not Fixtures.aligned(sample, reserved.slots[1])) then
                sample = nil
            elseif actor and actor.usingFixture and sample.occupant ~= actor.ticket then
                sample = nil
            elseif sample.occupant ~= false and (not actor or actor.ticket ~= sample.occupant
                or not actor.task or actor.task.phase ~= "perform") then
                sample = nil
            end
        end
        self.samples[id], self.present[id] = sample, sample ~= nil
    else
        self.present[id] = observedType == object.expectedType
    end
    if not self.present[id] then
        for token in pairs(self.claims) do
            if token.objectId == id then self:release(token) end
        end
    end
    return self.present[id]
end

-- Inspect without claiming, so weighted selection only includes free spots.
function Activities:available(id, count)
    local spot = self.spots[id]
    if not spot or not Records.integer(count) or count == 0 or count > spot.capacity then return nil, "invalid-count" end
    if spot.requiresPartner and count < 2 then return nil, "needs-partner" end
    if spot.objectId then
        if self.objects[spot.objectId].kind == "decoration" then return nil, "props-disabled" end
        if not self.present[spot.objectId] then return nil, "object-unavailable" end
    end
    local keys, selected = {}, {}
    for _, slot in ipairs(spot.slots) do
        local key = self.def.id .. "/" .. id .. "/" .. slot.id
        if not self.occupied[key] then
            table.insert(keys, key)
            table.insert(selected, slot)
        end
        if #keys == count then break end
    end
    if #keys < count then return nil, "occupied" end
    local fixture = self.samples[spot.objectId]
    if fixture then
        if not Fixtures.aligned(fixture, selected[1]) then return nil, "point-misaligned" end
        -- Prevent double booking through two spot names or object aliases.
        for _, key in ipairs({"object/" .. spot.objectId, "identity/" .. fixture.identity, "point/" .. fixture.point}) do
            if self.occupied[key] then return nil, "occupied" end
            table.insert(keys, key)
        end
    end
    return table.freeze({keys = table.freeze(keys), slots = table.freeze(selected),
        objectId = spot.objectId, fixture = fixture})
end

function Activities:reserve(id, count)
    local token, issue = self:available(id, count)
    if not token then return nil, issue end
    for _, key in ipairs(token.keys) do self.occupied[key] = token end
    self.claims[token] = true
    return token
end

return Activities

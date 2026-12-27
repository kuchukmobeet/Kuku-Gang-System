local Records = require("@/records")
local Catalog = require("@/catalog")
local Factions = require("@/factions")
local G = require("@/geometry")
local Placement = require("@/placement")
local Activities = require("@/activities")
local Territories = {}
Territories.__index = Territories

function Territories.new(limit)
    return setmetatable({ledger = Placement.new(limit), watches = {}}, Territories)
end

-- Caller supplies observations and the eligible roster for this tick. No spawning here.
function Territories:step(state, player, rosters, passes, probe, dispatch, environment)
    environment = environment or {}
    if self.session ~= state.sessionId then
        assert(self.ledger.count == 0, "unreconciled-bindings")
        self.session, self.watches = state.sessionId, {}
        self.ledger.cursor = nil
    end
    local requests, transitions = {}, {}
    for id, row in pairs(state.records) do
        if row.kind == "territory" then
            local watch = self.watches[id] or {}
            self.watches[id] = watch
            if watch.revision ~= row.revision then watch.outsideSince = nil end
            transitions[id] = G.observe(watch, row.data, player, state.clock.worldTimeMs)
            local target, profile = Activities.target(watch, row.data, state.clock.worldTimeMs,
                environment.minute, environment.weather, environment.weatherVerified)
            if row.data.population.composition or state.mappings[id] then
                target, profile = row.data.population.target, "fixed-composition"
            end
            watch.profile = profile
            table.insert(requests, {def = row.data, watch = watch, members = rosters[id] or {}, target = target,
                live = environment.live == true, sessionId = state.sessionId})
        end
    end
    local tickets, reports = self.ledger:allocate(requests, passes, probe, dispatch)
    return tickets, reports, transitions
end

local function validName(text)
    return type(text) == "string" and text:find("%S") ~= nil
end

local function restriction(pool, faction)
    if pool == nil or pool == "inherit_faction" then return true end
    if not Records.list(pool) or #pool == 0 then return false end
    local seen = {}
    for _, pair in ipairs(pool) do
        if type(pair) ~= "table" or not Catalog.resolve(faction, pair.model, pair.lookId) then return false end
        local key = pair.model .. "/" .. pair.lookId
        if seen[key] then return false end
        seen[key] = true
    end
    return true
end

local function population(p, boundary, faction)
    if type(p) ~= "table" then return "missing-population" end
    local min = if p.min == nil then 0 else p.min
    if not Records.integer(min) or not Records.integer(p.target) or not Records.integer(p.max)
        or min > p.target or p.target > p.max then return "invalid-counts" end
    if not G.finite(p.activationDistance) or not G.finite(p.deactivationDistance)
        or p.activationDistance < boundary.radius or p.activationDistance >= p.deactivationDistance
        or not G.nonnegative(p.deactivationDelaySeconds) or not G.finite(p.deactivationDelaySeconds * 1000) then
        return "invalid-activation"
    end
    if not restriction(p.modelPool, faction) then return "invalid-model-pool" end
end

-- A later faction edit must not strand a local restriction on a missing look.
function Territories.compatible(def, faction)
    if not restriction(def.population.modelPool, faction) then return false end
    for _, anchor in ipairs(def.spawnAnchors) do
        if not restriction(anchor.allowedLooks, faction) then return false end
    end
    return true
end

local function anchors(draft, faction)
    local b, seen = draft.boundary, {}
    if not Records.list(draft.spawnAnchors) then return "invalid-anchors" end
    for _, a in ipairs(draft.spawnAnchors) do
        if type(a) ~= "table" or not Catalog.id(a.id) or seen[a.id] then return "invalid-anchor-id" end
        seen[a.id] = true
        if not G.point(a.position) or not G.heading(a.headingRadians) then return "invalid-transform" end
        if not Records.integer(a.capacity) or a.capacity == 0 or not G.nonnegative(a.weight)
            or (a.radius ~= nil and not G.nonnegative(a.radius))
            or (a.spacing ~= nil and not G.nonnegative(a.spacing)) then return "invalid-anchor-limits" end
        if (a.enabled ~= nil and type(a.enabled) ~= "boolean")
            or (a.access ~= nil and a.access ~= "inside" and a.access ~= "external")
            or (a.groundPolicy ~= "probe" and a.groundPolicy ~= "authored") then return "invalid-policy" end
        if not G.context(b, a.position, b.interior) or (a.floor ~= nil and a.floor ~= b.floor)
            or (a.access ~= "external" and not G.inside(b, a.position, b.interior)) then return "anchor-outside" end
        if not restriction(a.allowedLooks, faction) then return "invalid-anchor-looks" end
    end
end

function Territories.compile(draft, faction)
    if type(draft) ~= "table" or draft.schemaVersion ~= 1 or not Catalog.id(draft.id)
        or not Records.integer(draft.revision) or draft.revision == 0 or not validName(draft.name) then
        return nil, "invalid-territory"
    end
    if not faction or draft.factionId ~= faction.id then return nil, "missing-owner" end
    local display = draft.display
    if display ~= nil and (type(display) ~= "table"
        or (display.label ~= nil and not validName(display.label))
        or (display.color ~= nil and (type(display.color) ~= "string" or not display.color:match("^#%x%x%x%x%x%x$")))
        or (display.marker ~= nil and type(display.marker) ~= "boolean")
        or (display.showBoundary ~= nil and type(display.showBoundary) ~= "boolean")) then
        return nil, "invalid-display"
    end
    local b = draft.boundary
    local issue = G.validate(b)
    if issue then return nil, issue end
    if b.type ~= "circle" then return nil, "polygon-disabled" end
    if b.interior ~= nil then return nil, "interior-disabled" end
    if b.floor ~= nil and not Catalog.id(b.floor) then return nil, "invalid-floor" end
    issue = population(draft.population, b, faction) or anchors(draft, faction)
    if issue then return nil, issue end
    local prepared, reason = Activities.prepare(draft)
    if not prepared then return nil, reason end
    return Records.capture(prepared)
end

function Territories.command(view, draft)
    local row = view.records[draft.id]
    return {
        action = "territory-save", id = draft.id, draft = draft,
        worldId = view.worldId, sessionId = view.sessionId, expectedWorldRevision = view.worldRevision,
        expectedRevision = if row then row.revision else 0,
    }
end

-- An unverified fictional template. It consumes no world slots until copied.
Territories.builtins = table.freeze({
    tideworks_quay = assert(Territories.compile({
        id = "tideworks_quay", schemaVersion = 1, revision = 1, factionId = "tideworks",
        name = "Tideworks Quay", display = {label = "Quay", color = "#1D777E", marker = false},
        boundary = {type = "circle", center = {120,-440,14}, radius = 25, minZ = 10, maxZ = 20},
        population = {min = 0, target = 2, max = 4, activationDistance = 90, deactivationDistance = 120,
            deactivationDelaySeconds = 10, modelPool = "inherit_faction"},
        spawnAnchors = {{id = "gate", position = {118,-438,14}, radius = 2, headingRadians = 0,
            weight = 1, capacity = 2, groundPolicy = "probe"}},
        roaming = {mode = "bounded_wander", radius = 12, pauseSeconds = {2,8}},
        routes = {{id = "dock_walk", style = "reverse", points = {
            {position = {118,-438,14}}, {position = {108,-444,14}, waitSeconds = 3},
        }}},
        activitySpots = {{id = "meeting", type = "conversation", position = {125,-440,14},
            capacity = 2, weight = 1, durationSeconds = {15,45}}},
    }, Factions.builtins.tideworks)),
})

function Territories.warnings(view, draft)
    local usable, overlaps = 0, {}
    for _, a in ipairs(draft.spawnAnchors) do
        if a.enabled ~= false and a.weight > 0 then usable += a.capacity end
    end
    for id, row in pairs(view.records) do
        if row.kind == "territory" and id ~= draft.id then
            local b, other = draft.boundary, row.data.boundary
            if G.heightOverlap(b, other) and G.distance(b.center, other.center)
                <= draft.population.activationDistance + row.data.population.activationDistance then
                table.insert(overlaps, id)
            end
        end
    end
    table.sort(overlaps)
    return usable, overlaps
end

function Territories.plan(base, cmd, nextState)
    local original = base.records[cmd.id]
    if not Catalog.id(cmd.id) or type(cmd.draft) ~= "table" or cmd.id ~= cmd.draft.id then
        return nil, "wrong-draft"
    end
    if original and original.kind ~= "territory" then return nil, "occupied-id" end
    if Territories.builtins[cmd.id] then return nil, "read-only" end
    if cmd.expectedRevision ~= (if original then original.revision else 0)
        or cmd.draft.revision ~= (if original then original.revision else 1) then return nil, "stale-draft" end
    local draft = table.clone(cmd.draft)
    draft.revision = cmd.expectedRevision + 1
    local def, reason = Territories.compile(draft, Factions.find(base, draft.factionId))
    if not def then return nil, reason end
    local owners = table.clone(base.owners)
    local owner = owners[def.id] or def.factionId
    if owner ~= def.factionId and not Territories.compatible(def, Factions.find(base, owner)) then
        return nil, "incompatible-current-owner"
    end
    owners[def.id] = owner
    nextState.owners = table.freeze(owners)
    local refs = {def.factionId}
    if owner ~= def.factionId then table.insert(refs, owner) end
    return {{kind = "territory", id = def.id, expectedRevision = cmd.expectedRevision,
        data = def, refs = table.freeze(refs)}}
end

return table.freeze(Territories)

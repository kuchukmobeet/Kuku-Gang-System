local G = require("@/geometry")
local Territories = require("@/territories")

local function site(change)
    local draft = mutable(COURTYARD)
    if change then change(draft) end
    return draft
end

local function invalidSite(issue, change)
    local def, reason = Territories.compile(site(change), HARBOR)
    equal("blocked", nil, def)
    equal("issue", issue, reason)
end

test("territory", function()
    local w = setup()
    local d = site()
    d.display = {label = "Dock", color = "#AABBCC", marker = true, showBoundary = false}
    d.population.modelPool = {{model = HARBOR.models[1].model, lookId = "default"}}
    reject(w, Territories.command(w.state, d), "missing-owner")
    equal("faction", true, save(w, HARBOR))
    equal("saved", true, w:apply(Territories.command(w.state, d)))
    equal("revision", 1, w.state.records[AREA].revision)
    equal("marker", true, w.state.records[AREA].data.display.marker)
    equal("local-pool", "default", w.state.records[AREA].data.population.modelPool[1].lookId)
    local changed = site()
    changed.factionId, changed.name = "tideworks", "New courtyard"
    equal("edit", true, w:apply(Territories.command(w.state, changed)))
    equal("id", AREA, w.state.records[AREA].id)
    equal("initial", "tideworks", w.state.records[AREA].data.factionId)
    equal("current", FACTION, w.state.owners[AREA])
    equal("refs", 2, #w.state.records[AREA].refs)
    reject(w, Territories.command(w.state, d), "stale-draft")
    reject(w, action(w, "delete"), "in-use")
    invalidSite("invalid-model-pool", function(def) def.population.modelPool = {{model = "absent"}} end)
end)

test("geometry", function()
    local b = COURTYARD.boundary
    for _, distance in ipairs({24.99, 25, 25.01, 26}) do
        equal("edge", distance <= 25, G.inside(b, {120 + distance, -440, 14}))
    end
    local upper = {type = "circle", center = {120,-440,24}, radius = 25, minZ = 21, maxZ = 30}
    equal("separate", false, G.heightOverlap(b, upper))
    for _, z in ipairs({9.99, 10, 20, 20.01, 21, 30, 30.01}) do
        equal("ground", z >= 10 and z <= 20, G.inside(b, {120,-440,z}))
        equal("upper", z >= 21 and z <= 30, G.inside(upper, {120,-440,z}))
    end
    equal("unknown", nil, G.inside(b, {0/0,-440,14}))
    invalidSite("invalid-center", function(d) d.boundary.center[1] = math.huge end)
    invalidSite("invalid-radius", function(d) d.boundary.radius = 0 end)
    invalidSite("invalid-height", function(d) d.boundary.maxZ = 9 end)
    invalidSite("invalid-transform", function(d) d.spawnAnchors[1].headingRadians = 90 end)
    invalidSite("invalid-activation", function(d) d.population.activationDistance = 24 end)
    invalidSite("invalid-activation", function(d) d.population.deactivationDistance = 90 end)
    invalidSite("invalid-activation", function(d) d.population.deactivationDelaySeconds = -1 end)
end)

test("activation", function()
    local watch, enters, exits = {}, 0, 0
    local function sample(ms, x, expected)
        local result = G.observe(watch, COURTYARD, {120 + x, -440, 14}, ms)
        if result == "activate" then enters += 1 elseif result == "retire" then exits += 1 end
        equal("transition", expected, result)
    end
    sample(0, 0/0, "unknown")
    sample(1, 90.01, "inactive")
    sample(2, 90, "activate")
    sample(3, 89.99, "active")
    sample(4, 119.99, "active")
    sample(5, 120, "active")
    sample(6, 120.01, "grace")
    sample(9006, 120, "active")
    sample(9007, 121, "grace")
    sample(19007, math.huge, "unknown")
    equal("no-placement", false, watch.ready)
    equal("hold-active", true, watch.active)
    sample(19008, 121, "grace")
    sample(29007, 121, "grace")
    sample(29008, 121, "retire")
    sample(30000, 121, "inactive")
    equal("activations", 1, enters)
    equal("retirements", 1, exits)
    equal("below", "activate", G.observe({}, COURTYARD, {209.99,-440,14}, 0))
    local other = {active = true}
    equal("height-exit", "grace", G.observe(other, COURTYARD, {120,-440,24}, 1))
    equal("height-retire", "retire", G.observe(other, COURTYARD, {120,-440,24}, 10001))
end)

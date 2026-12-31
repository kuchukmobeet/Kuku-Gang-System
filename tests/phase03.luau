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
    reject(w, action(w, "save", {draft = dressed()}), "territory-look-in-use")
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

local Placement = require("@/placement")
local function roster(prefix, count)
    local list = {}
    for n = count, 1, -1 do
        table.insert(list, {id = prefix .. n, model = HARBOR.models[1].model, lookId = "default"})
    end
    return list
end

local function request(d, count)
    return {def = assert(Territories.compile(d, HARBOR)), watch = {ready = true}, members = roster("m", count)}
end

test("overlap", function()
    local w = setup()
    assert(save(w, HARBOR))
    assert(w:apply(Territories.command(w.state, COURTYARD)))
    local other = site(function(d) d.id = "another" end)
    assert(w:apply(Territories.command(w.state, other)))
    local runtime = Territories.new(3)
    local candidates = {[AREA] = roster("b", 6), another = roster("a", 6)}
    local tickets, reports, events = runtime:step(w.state, COURTYARD.boundary.center, candidates, 3)
    equal("both-active", "activate", events.another)
    equal("other-active", "activate", events[AREA])
    equal("limited", 3, #tickets)
    equal("first", "a1", tickets[1].memberId)
    equal("second", "b1", tickets[2].memberId)
    equal("third", "a2", tickets[3].memberId)
    equal("missing-a", 4, reports.another.unplaced)
    equal("missing-b", 5, reports[AREA].unplaced)
    equal("reason", true, reports[AREA].reasons["global-cap"])
    runtime.ledger:update(tickets[3], "departed")
    local held = runtime:step(w.state, nil, candidates, 2)
    equal("unknown-no-grants", 0, #held)
    local nextTick = runtime:step(w.state, COURTYARD.boundary.center, candidates, 2)
    equal("rotated", "b2", nextTick[1].memberId)
    equal("other-kept", true, tickets[1] == runtime.ledger.bindings.a1.ticket)
end)

test("placement", function()
    invalidSite("invalid-counts", function(d) d.population.min = 7 end)
    invalidSite("invalid-counts", function(d) d.population.target = 10 end)
    invalidSite("invalid-counts", function(d) d.population.target = -1 end)
    invalidSite("invalid-counts", function(d) d.population.max = 8.5 end)
    invalidSite("invalid-anchor-id", function(d) d.spawnAnchors[2].id = d.spawnAnchors[1].id end)
    invalidSite("invalid-anchor-limits", function(d) d.spawnAnchors[2].weight = -1 end)
    invalidSite("invalid-anchor-limits", function(d) d.spawnAnchors[2].capacity = 1.1 end)
    invalidSite("anchor-outside", function(d) d.spawnAnchors[1].position[1] = 150 end)
    invalidSite("anchor-outside", function(d) d.spawnAnchors[1].floor = "upper" end)
    local d = site()
    local a = d.spawnAnchors[2]
    a.weight, a.access, a.position[1] = 4, "external", 150
    a.allowedLooks = {{model = HARBOR.models[1].model, lookId = "default"}}
    local row = request(d, 2)
    local ledger = Placement.new(6)
    local tickets = ledger:allocate({row}, 1)
    equal("one-per-pass", 1, #tickets)
    equal("weight", "courtyard_west", tickets[1].anchorId)
    equal("heading", 1.57, tickets[1].headingRadians)
    equal("external", 150, tickets[1].position[1])
    row.members[1].model = "other"
    local more = ledger:allocate({row}, 1)
    equal("restricted", "courtyard_entry", more[1].anchorId)
end)

test("capacity", function()
    local row, ledger = request(COURTYARD, 6), Placement.new(5)
    local seen = 0
    local tickets, reports = ledger:allocate({row}, 6, nil, function(ticket)
        if ledger.bindings[ticket.memberId].ticket == ticket then seen += 1 end
        if seen == 1 then error("unknown result") end
        return true
    end)
    equal("reserved-before", 5, seen)
    equal("pending", "pending", ledger.bindings.m2.status)
    equal("ambiguous", "uncertain", ledger.bindings.m1.status)
    equal("global-limit", 5, ledger.count)
    equal("waiting", 1, reports[AREA].unplaced)
    equal("still-full", 0, #ledger:allocate({row}, 6))
    equal("confirmed-failure", true, ledger:update(tickets[1], "failed"))
    equal("no-double-release", false, ledger:update(tickets[1], "failed"))
    local replacement = ledger:allocate({row}, 1)
    equal("retry", "m1", replacement[1].memberId)
    equal("late", false, ledger:update(tickets[1], "departed"))
    ledger:update(replacement[1], "active")
    equal("active-safe", false, ledger:update(replacement[1], "failed"))
    ledger:update(replacement[1], "retiring")
    equal("still-counted", 5, ledger.count)
    equal("departed", true, ledger:update(replacement[1], "departed"))
    equal("freed", 4, ledger.count)
    local small = site()
    small.population.max, small.population.target = 1, 1
    local preview = request(small, 2)
    preview.members[2].preview = true
    local shared = Placement.new(3)
    local temp, shortage = shared:allocate({preview}, 2)
    equal("preview", true, temp[1].preview)
    equal("holds-slot", 1, shared.count)
    equal("still-needed", 1, shortage[AREA].unplaced)
    equal("hard-max", true, shortage[AREA].reasons["territory-cap"])
    local refused = Placement.new(3)
    refused:allocate({row}, 1, nil, function() return false end)
    equal("refusal-release", 0, refused.count)
end)

test("probes", function()
    local point = COURTYARD.boundary.center
    local function height(expected, policy, observation, live)
        local _, status = Placement.height(point, policy, observation, live)
        equal("height", expected, status)
    end
    height("authored", "authored")
    height("fallback", "probe")
    height("approximate", "probe", {status = "approximate", z = 14})
    height("ground-unverified", "probe", {status = "approximate", z = 14, ground = true}, true)
    local proof = {status = "exact", z = 14}
    height("ground-unverified", "probe", proof, true)
    proof.ground = true
    height("floor-unverified", "probe", proof, true)
    proof.floor = true
    height("path-unverified", "probe", proof, true)
    proof.traversal = true
    height("exact", "probe", proof, true)
    local row, count = request(COURTYARD, 1), 0
    row.live = true
    local tickets, report = Placement.new(6):allocate({row}, 4, function()
        count += 1
        return {status = "exact", ground = true, z = 24, floor = true, traversal = true}
    end)
    equal("attempt-budget", 8, count)
    equal("wrong-floor", 0, #tickets)
    equal("reason", true, report[AREA].reasons["wrong-floor"])
    local w = setup()
    assert(save(w, HARBOR))
    assert(w:apply(Territories.command(w.state, COURTYARD)))
    local dispatched = false
    local unproven, deferred = Territories.new(6):step(w.state, point, {[AREA] = roster("p", 1)}, 1,
        nil, function() dispatched = true end, {live = true})
    equal("unproven", 0, #unproven)
    equal("blocked-dispatch", false, dispatched)
    equal("blocked-ground", true, deferred[AREA].reasons["ground-unverified"])
end)

test("shortfall", function()
    local d = site()
    d.spawnAnchors[2].enabled = false
    local row, ledger = request(d, 6), Placement.new(9)
    local tickets, reports = ledger:allocate({row}, 6)
    equal("placed", 3, #tickets)
    equal("unplaced", 3, reports[AREA].unplaced)
    equal("capacity", true, reports[AREA].reasons["no-anchor"])
    equal("no-substitutes", 0, #ledger:allocate({row}, 6))
    for i, ticket in ipairs(tickets) do
        equal("requested", "m" .. i, ticket.memberId)
        equal("within-radius", true, G.distance(ticket.position, d.spawnAnchors[1].position) <= 2.00001)
        for j = 1, i - 1 do equal("spacing", true, G.distance(ticket.position, tickets[j].position) >= 1) end
    end
    d.spawnAnchors[1].radius = 0
    local blocked, report = Placement.new(9):allocate({request(d, 2)}, 2)
    equal("no-stacking", 1, #blocked)
    equal("spacing-reason", true, report[AREA].reasons.spacing)
end)

local Activities = require("@/activities")

local function route(d)
    d.routes = {{id = "lap", style = "reverse", points = {
        {position = {118,-438,14}, waitSeconds = 1, headingRadians = 0},
        {position = {108,-444,14}, waitSeconds = 2, headingRadians = 1.57},
    }}}
    d.roaming = {mode = "route", routeId = "lap", pauseSeconds = {1,5},
        returnPolicy = "return_anchor", anchorId = "courtyard_entry"}
end

local function aligned(d)
    local spot = d.activitySpots[1]
    spot.cooldownSeconds = 30
    spot.slots = {
        {id = "west", position = {124,-440,14}, approach = {123,-440,14}, headingRadians = 0},
        {id = "east", position = {126,-440,14}, approach = {127,-440,14}, headingRadians = math.pi},
    }
end

test("fixture-authoring",function()
    local function setup(d)
        aligned(d)
        local s=d.activitySpots[1]
        s.objectId,s.type,s.requiresPartner="chair","rest",false
        d.objects={{id="chair",kind="existing",expectedType="seat",position=s.position,
            fixture={model="test_chair",headingRadians=0,scenario="test_sit"}}}
    end
    invalidSite("invalid-fixture-slot",setup)
    invalidSite("invalid-fixture-slot",function(d)
        setup(d)
        d.activitySpots[1].capacity=1
        d.activitySpots[1].slots=nil
    end)
    for _,key in ipairs({"model","headingRadians","scenario"}) do
        invalidSite("invalid-fixture",function(d) setup(d) d.objects[1].fixture[key]=nil end)
    end
    invalidSite("invalid-fixture",function(d) setup(d) d.objects[1].kind="decoration" end)
    invalidSite("invalid-fixture",function(d) setup(d) d.objects[1].fixture.identity="old-chair" end)
end)

test("movement", function()
    for _, style in ipairs({"reverse", "loop", "stop"}) do
        local d = site(route)
        d.routes[1].style = style
        local def = assert(Territories.compile(d, HARBOR))
        equal("style", style, def.routes[1].style)
        equal("order", 108, def.routes[1].points[2].position[1])
    end
    invalidSite("invalid-pause", function(d) d.roaming.pauseSeconds = {3,2} end)
    invalidSite("invalid-roaming-bounds", function(d) d.roaming.radius = 26 end)
    invalidSite("invalid-roaming-bounds", function(d) d.roaming.center = {140,-440,14} end)
    invalidSite("invalid-waypoint", function(d) route(d) d.routes[1].points[2].waitSeconds = -1 end)
    invalidSite("invalid-waypoint", function(d) route(d) d.routes[1].points[1].position[3] = 24 end)
    invalidSite("unreachable-waypoint", function(d) route(d) d.routes[1].points[1].reachable = false end)
    invalidSite("invalid-endpoint", function(d) route(d) d.routes[1].style = "teleport" end)
    invalidSite("missing-route", function(d) route(d) d.roaming.routeId = "absent" end)
    invalidSite("missing-return-anchor", function(d) route(d) d.spawnAnchors[1].enabled = false end)
    invalidSite("invalid-return", function(d) d.roaming.returnPolicy = "any" end)
end)

test("social", function()
    local def = assert(Territories.compile(site(aligned), HARBOR))
    local spot = def.activitySpots[1]
    equal("approach", 123, spot.slots[1].approach[1])
    equal("facing", math.pi, spot.slots[2].headingRadians)
    equal("cooldown", 30, spot.cooldownSeconds)
    local activity = Activities.new(def)
    equal("partner", nil, activity:reserve(spot.id, 1))
    local pair = assert(activity:reserve(spot.id, 2))
    equal("both", 2, #pair.keys)
    equal("no-double-booking", nil, activity:reserve(spot.id, 2))
    equal("release", true, activity:release(pair))
    equal("released-once", false, activity:release(pair))
    invalidSite("invalid-partners", function(d) d.activitySpots[1].capacity = 1 end)
    invalidSite("invalid-duration", function(d) d.activitySpots[1].durationSeconds = {10,0} end)
    invalidSite("invalid-duration", function(d) d.activitySpots[1].cooldownSeconds = -1 end)
    invalidSite("invalid-slot-count", function(d) aligned(d) d.activitySpots[1].slots[2] = nil end)
    invalidSite("invalid-slot-transform", function(d) aligned(d) d.activitySpots[1].slots[1].approach[1] = 200 end)
    invalidSite("missing-object", function(d) d.activitySpots[1].objectId = "absent" end)
end)

local function windows(d)
    d.windows = {
        {profile = "night", startMinute = 1320, endMinute = 120, target = 3},
        {profile = "rain", startMinute = 120, endMinute = 240, target = 8, weather = "rain"},
    }
end

test("schedules", function()
    local def = assert(Territories.compile(site(windows), HARBOR))
    for _, t in ipairs({1320,1439,0,119}) do equal("night", "night", Activities.profile(def, t)) end
    equal("before", "all_day", Activities.profile(def, 1319))
    equal("after", "all_day", Activities.profile(def, 120))
    equal("unknown", "all_day", Activities.profile(def, nil))
    equal("invalid", "all_day", Activities.profile(def, 1440))
    equal("no-weather", "all_day", Activities.profile(def, 120, "rain", false))
    equal("verified", "rain", Activities.profile(def, 120, "rain", true))
    equal("exclusive", "all_day", Activities.profile(def, 240, "rain", true))
    local watch = {ready = true}
    equal("normal", 6, Activities.target(watch, def, 0, 1300))
    equal("transition", 6, Activities.target(watch, def, 10000, 1320))
    equal("gradual", 5, Activities.target(watch, def, 11000, 1320))
    equal("minimum", 3, Activities.target(watch, def, 15000, 5))
    equal("unknown-time", 3, Activities.target(watch, def, 16000, nil))
    equal("recover", 4, Activities.target(watch, def, 17000, nil))
    invalidSite("overlapping-windows", function(d) windows(d) d.windows[2].startMinute = 119 end)
    invalidSite("invalid-window", function(d) windows(d) d.windows[1].startMinute = 120 end)
    invalidSite("invalid-window-target", function(d) windows(d) d.windows[2].target = 10 end)
end)

test("objects", function()
    local d = site(aligned)
    d.objects = {
        {id = "bench", kind = "existing", expectedType = "seat", position = {125,-440,14}},
        {id = "crate", kind = "decoration", model = "box", position = {120,-440,14},
            headingRadians = 0, visibilityDistance = 25},
    }
    local id = d.activitySpots[1].id
    d.activitySpots[1].objectId = "bench"
    local activity = Activities.new(assert(Territories.compile(d, HARBOR)))
    equal("missing", nil, activity:reserve(id, 2))
    equal("mismatch", false, activity:observe("bench", "table"))
    equal("verified", true, activity:observe("bench", "seat"))
    local pair = assert(activity:reserve(id, 2))
    equal("disappeared", false, activity:observe("bench", nil))
    equal("released", nil, next(activity.occupied))
    equal("no-reclaim", false, activity:release(pair))
    equal("retained", "existing", activity.objects.bench.kind)
    equal("invalidated", nil, activity:reserve(id, 2))
    d.activitySpots[1].objectId = "crate"
    local props = Activities.new(assert(Territories.compile(d, HARBOR)))
    equal("no-adoption", false, props:observe("crate", "box"))
    local _, reason = props:reserve(id, 2)
    equal("extension", "props-disabled", reason)
end)

test("extensions", function()
    local polygon = {type = "polygon", minZ = 10, maxZ = 20, vertices = {{0,0},{4,0},{4,4},{0,4}}}
    equal("valid", nil, G.validate(polygon))
    equal("edge", true, G.inside(polygon, {4,2,10}))
    equal("vertex", true, G.inside(polygon, {4,4,20}))
    equal("inside", true, G.inside(polygon, {2,2,14}))
    equal("outside", false, G.inside(polygon, {4.01,2,14}))
    equal("floor", false, G.inside(polygon, {2,2,21}))
    equal("overlap", true, G.heightOverlap(polygon, {minZ = 20, maxZ = 25}))
    equal("disjoint", false, G.heightOverlap(polygon, {minZ = 21, maxZ = 25}))
    invalidSite("polygon-disabled", function(d) d.boundary = polygon end)
    invalidSite("interior-disabled", function(d) d.boundary.interior = "hall" end)
    local b = mutable(COURTYARD.boundary)
    b.interior = "hall"
    equal("unknown", nil, G.inside(b, b.center))
    equal("wrong-room", false, G.inside(b, b.center, "yard"))
    polygon.vertices = {{0,0},{4,4},{0,4},{4,0}}
    equal("crossing", "self-intersection", G.validate(polygon))
    polygon.vertices = {{0,0},{0,0},{4,4}}
    equal("zero-edge", "empty-edge", G.validate(polygon))
    polygon.vertices = {{0,0},{1,1},{4,4}}
    equal("zero-area", true, G.validate(polygon) ~= nil)
end)

test("courtyard", function()
    local w = setup()
    assert(save(w, HARBOR))
    assert(w:apply(Territories.command(w.state, COURTYARD)))
    local def = w.state.records[AREA].data
    equal("original", 1, def.revision)
    equal("target", 6, def.population.target)
    equal("maximum", 9, def.population.max)
    equal("anchors", 2, #def.spawnAnchors)
    equal("seats", 2, #def.activitySpots[1].slots)
    equal("unaligned", true, def.activitySpots[1].slots[1].unaligned)
    local runtime = Territories.new(9)
    local tickets, reports = runtime:step(w.state, def.boundary.center, {[AREA] = roster("m",6)}, 6)
    equal("placed", 6, #tickets)
    equal("missing", 0, reports[AREA].unplaced)
    for _, a in ipairs(def.spawnAnchors) do
        equal("nominal", 3, a.capacity)
        equal("actual", 3, runtime.ledger:used(AREA, a.id))
    end
    local richer = site(route)
    aligned(richer)
    windows(richer)
    assert(w:apply(Territories.command(w.state, richer)))
    local reopened = World.reopen(w:save())
    local row = reopened.state.records[AREA]
    equal("retained", true, normalize(w.state.records[AREA]) == normalize(row))
    equal("owner", FACTION, reopened.state.owners[AREA])
    equal("anchor", "courtyard_west", row.data.spawnAnchors[2].id)
    equal("route", "lap", row.data.routes[1].id)
    equal("slot", "west", row.data.activitySpots[1].slots[1].id)
    trace("courtyard", {owners = reopened.state.owners, refs = row.refs, routes = row.data.routes,
        anchors = {row.data.spawnAnchors[1].id, row.data.spawnAnchors[2].id}, spots = row.data.activitySpots})
end)

test("territory-draft", function()
    local w, controller, fake = setup()
    assert(save(w, HARBOR))
    assert(w:apply(Territories.command(w.state, COURTYARD)))
    fake.tick(0)
    local source = Territories.builtins.tideworks_quay
    reject(w, Territories.command(w.state, source), "read-only")
    equal("immutable", false, pcall(function() source.population.target = 1 end))
    local lines = {}
    fake.api.ui.text = function(text) lines[text] = true end
    fake.api.ui.button = function(label) return label == "Duplicate Tideworks Quay" end
    fake.menu()
    equal("draft", "tideworks_quay_1", controller.draft.id)
    fake.api.ui.button = function(label) return label == "Initial owner " .. FACTION or label == "Save territory" end
    fake.api.ui.slider_float = function(label) return 5, label=="Radius" end
    fake.api.ui.slider_int = function(label) return 3, label=="Target" end
    fake.menu()
    equal("warning", true, lines["Insufficient anchor capacity"])
    equal("overlap", true, lines["Activation overlaps " .. AREA])
    local before = w.state
    fake.tick(0)
    equal("validation", "invalid-waypoint", controller.issue)
    equal("unchanged", true, w.state == before)
    equal("kept", 5, controller.draft.boundary.radius)
    fake.api.ui.slider_float = function(label) return 20, label=="Radius" end
    fake.menu()
    fake.tick(0)
    equal("saved", nil, controller.draft)
    local saved = w.state.records.tideworks_quay_1.data
    equal("copy-radius", 20, saved.boundary.radius)
    equal("original-radius", 25, source.boundary.radius)
    equal("copy-owner", FACTION, w.state.owners.tideworks_quay_1)
    equal("no-natives", 0, fake.calls)
end)

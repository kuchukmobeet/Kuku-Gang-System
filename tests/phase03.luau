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

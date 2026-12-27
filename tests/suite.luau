-- Appended only to the temporary test package. Host, World, UI and app
-- are the same bindings used by the unmodified entry point.
local Fake = require("@/fake")
local Sources = require("@/sources")
local cases = {}
local count = 0
local current
local function test(name, fn)
    table.insert(cases, {name = name, run = fn})
end

local function equal(key, expected, actual)
    count += 1
    if expected ~= actual then
        vise.log("FAIL " .. current .. " " .. key .. " " .. tostring(expected) .. " " .. tostring(actual))
        error("assertion")
    end
end

local function setup()
    local fake = Fake.new()
    local adapter = Host.new(fake.api)
    local w = World.new("test", SEED, function(code) adapter:report(code) end)
    local controller = UI.new(w, adapter)
    adapter:attach(controller)
    return w, controller, fake, adapter
end

local function edit(id, rev)
    return {id = id, expectedRevision = rev or 0, kind = "member", data = {name = "A"}}
end

local function command(view, ...)
    return {
        sessionId = view.sessionId, worldId = view.worldId,
        expectedWorldRevision = view.worldRevision, changes = {...},
    }
end

local function reject(w, request, expected)
    local before = w.state
    local ok, reason = w:apply(request)
    equal("rejected", false, ok)
    equal("reason", expected, reason)
    equal("no-mutation", true, before == w.state)
end

test("loader", function()
    local counts = require("@/load_counts")()
    for _, name in ipairs(MODULES) do equal("once-" .. name, 1, counts[name]) end
    equal("entry-tick", true, app.ticks > 0)
    equal("package", "kuku", vise.mod.id)
    equal("no-natives", false, vise.native and vise.native.available() or false)
    equal("time-frozen", 0, app.view.clock.worldTimeMs)
    equal("host-cache", true, require("@/host") == Host)
    equal("world-cache", true, require("@/world") == World)
    equal("ui-cache", true, require("@/ui") == UI)
    equal("sources-cache", true, require("@/sources") == Sources)
    equal("records-cache", true, require("@/records") == require("@/records"))
end)

test("capabilities", function()
    local empty = Host.new({})
    local _, _, _, adapter = setup()
    for _, name in ipairs({"storage", "time", "coordinates", "spawning", "appearance", "tasks", "ui"}) do
        equal("absent", false, empty.capabilities[name].available)
        equal("reason", true, #empty.capabilities[name].reason > 0)
        local supported = name == "time" or name == "storage" or name == "ui"
        equal(name, supported, adapter.capabilities[name].available)
    end
    local fake = Fake.new()
    fake.api.ui.available = function() error("no bridge") end
    local partial = Host.new(fake.api)
    equal("probe-error", false, partial.capabilities.ui.available)
    equal("storage-still-available", true, partial.capabilities.storage.available)
end)

test("menu", function()
    local w, controller, fake = setup()
    fake.menu()
    equal("rendered", true, fake.lastText ~= nil)
    local draft = edit("first")
    controller:menu(function(view, submit)
        equal("immutable", false, pcall(function() view.clock.carryMs = 10 end))
        equal("queued", true, submit(command(view, draft)))
        draft.data.name = "changed"
        equal("deferred", 0, w.state.worldRevision)
    end)
    equal("native-count", 0, fake.calls)
    fake.tick(0)
    equal("copy", "A", w.state.records.first.data.name)
    equal("nested-readonly", false, pcall(function() controller.view.records.first.data.name = "X" end))
    for i = 1, 16 do
        local request = command(w.state, edit("row" .. i))
        request.expectedWorldRevision = i
        equal("space", true, controller:enqueue(request))
    end
    local ok, reason = controller:enqueue(command(w.state, edit("extra")))
    equal("overflow", false, ok)
    equal("overflow-reason", "queue-full", reason)
    fake.tick(0)
    equal("budget", 12, #controller.queue)
    equal("fifo", 5, w.state.worldRevision)
    equal("tail", nil, w.state.records.row5)
end)

test("adapter", function()
    local w, _, fake, adapter = setup()
    fake.failOnce = true
    fake.tick(1)
    equal("diagnostic", "playing-failed", adapter.diagnostics[1])
    equal("frozen", 0, w.state.clock.worldTimeMs)
    fake.tick(0.25)
    equal("next-tick", 250, w.state.clock.worldTimeMs)
    fake.full = true
    equal("store-error", false, adapter:call("save", fake.api.storage.set, "slot", 1))
    equal("store-intact", nil, fake.api.storage.get("slot"))
    equal("store-code", "save-failed", adapter.diagnostics[2])
    fake.full = false
    equal("retry", true, adapter:call("save", fake.api.storage.set, "slot", 2))
    equal("stored", 2, fake.api.storage.get("slot"))
    equal("unknown", "unknown", fake.api.native.read())
    local old = fake:reserve(1)
    equal("occupied", nil, fake:reserve(1))
    fake:after(2, function() fake.api.native.write(1, old, "late") end)
    fake:cancel(1, old)
    local fresh = fake:reserve(1)
    fake:cancel(1, old)
    fake:step()
    equal("delayed", 0, #fake.writes)
    fake:step()
    equal("old", false, fake.writes[1].accepted)
    equal("new", true, fake.api.native.write(1, fresh, "current"))
    equal("attempts", 2, #fake.writes)
    equal("value", "current", fake.writes[2].value)
end)

test("transactions", function()
    local w, _, _, adapter = setup()
    local facts = {}
    w:subscribe(function() error("subscriber") end)
    w:subscribe(function(fact, state)
        table.insert(facts, {fact = fact, committed = state == w.state and state.records.second ~= nil})
    end)
    local first = edit("first")
    first.refs = {"second"}
    local initial = w.state
    local rival = command(initial, edit("third"))
    equal("commit", true, w:apply(command(initial, first, edit("second"))))
    equal("published", 2, #facts)
    equal("after-swap", true, facts[1].committed)
    equal("first", "first", facts[1].fact.id)
    equal("second", "second", facts[2].fact.id)
    equal("failure", "subscriber-failed", adapter.diagnostics[1])
    equal("readable", 1, w.state.records.second.revision)
    reject(w, rival, "stale-world")
    equal("winner-only", nil, w.state.records.third)
    local nextEdit = edit(nil)
    nextEdit.draw = "appearance"
    reject(w, command(w.state, nextEdit, edit("first", 0)), "stale-record")
    nextEdit.refs = {"absent"}
    reject(w, command(w.state, nextEdit), "missing-reference")
    reject(w, command(w.state, edit("dup"), edit("dup")), "invalid-id")
    reject(w, command(World.new("test", SEED).state, edit("x")), "wrong-session")
    local bad = command(w.state, edit("x"))
    bad.worldId = "another"
    reject(w, bad, "wrong-session")
    bad.changes[1].data.loop = bad
    reject(w, bad, "invalid-command")
    local sparse = command(w.state, edit("x"))
    sparse.changes[3] = edit("y")
    reject(w, sparse, "empty-update")
    local large = edit("x")
    large.data = table.create(5, string.rep("x", 4096))
    reject(w, command(w.state, large), "invalid-command")
    equal("no-extra-facts", 2, #facts)
    equal("no-counter", nil, w.state.counters.member)
    local rebind = edit("first", 1)
    rebind.rebind = true
    equal("rebind", true, w:apply(command(w.state, rebind)))
    equal("generation", 1, w.state.records.first.bindingGeneration)
    equal("revision", 2, w.state.records.first.revision)
    equal("world-revision", 2, w.state.worldRevision)
    equal("other-revision", 1, w.state.records.second.revision)
end)

test("clock", function()
    local w = setup()
    w:advance(0.00025, true)
    equal("carry", 0.25, w.state.clock.carryMs)
    for _, seconds in ipairs({0, -1, "x", false, 0/0, math.huge, -math.huge, 1e308}) do
        w:advance(seconds, true)
        equal("no-motion", 0, w.state.clock.worldTimeMs)
        equal("carry-intact", 0.25, w.state.clock.carryMs)
    end
    w:advance(nil, true)
    w:advance(1, false)
    w:advance(1, nil)
    w:advance(0.00075, true)
    equal("carried", 1, w.state.clock.worldTimeMs)
    equal("remainder", 0, w.state.clock.carryMs)
    w:advance(2, true)
    equal("advanced", 2001, w.state.clock.worldTimeMs)
    equal("no-edit", 0, w.state.worldRevision)
end)

test("streams", function()
    local streams = Sources.streams(1)
    local nextStream, roll = Sources.draw(streams.selection)
    equal("known-vector", 16807, nextStream.state)
    equal("bounded", true, roll >= 0 and roll < 1)
    local restored = {version = nextStream.version, state = nextStream.state}
    equal("resumed", 282475249, Sources.draw(restored).state)
    local w = setup()
    local before = w.state.streams
    local row = edit(nil)
    row.draw = "appearance"
    equal("insert", true, w:apply(command(w.state, edit("member_1"), row)))
    equal("skip-reserved", 2, w.state.counters.member)
    equal("id", "member_2", w.state.records.member_2.id)
    equal("changed", true, before.appearance.state ~= w.state.streams.appearance.state)
    for _, name in ipairs({"selection", "timing", "conflict"}) do
        equal("independent", before[name].state, w.state.streams[name].state)
        equal("version", 1, w.state.streams[name].version)
    end
end)

-- Stable serialization for comparison. Session tokens are runtime identities.
local function normalize(value)
    if type(value) == "string" then return #value .. ":" .. value end
    if type(value) ~= "table" then return type(value) .. "=" .. tostring(value) end
    local entries = {}
    for key, item in pairs(value) do
        table.insert(entries, normalize(key) .. ":" .. normalize(item))
    end
    table.sort(entries)
    return "{" .. table.concat(entries, ",") .. "}"
end

-- The offline console truncates long log lines. Frame each trace explicitly.
local function trace(key, value)
    local text = normalize(value)
    vise.log("SIZE " .. key .. " " .. #text)
    for start = 1, #text, 160 do
        vise.log("TRACE " .. key .. " " .. string.sub(text, start, start + 159))
    end
end

local replayFacts, replayStreams
test("replay", function()
    local w, controller, fake = setup()
    local facts = {}
    w:subscribe(function(fact) table.insert(facts, fact) end)
    local faction = {id = FACTION, kind = "fixture", expectedRevision = 0, data = {revision = FACTION_REV}}
    local area = {id = AREA, kind = "fixture", expectedRevision = 0, refs = {FACTION},
        data = {population = POPULATION, revision = AREA_REV}}
    equal("first-input", true, controller:enqueue(command(w.state, faction, area)))
    fake.tick(0.00025)
    for _, name in ipairs({"selection", "timing", "appearance", "conflict"}) do
        local row = edit(nil)
        row.draw = name
        row.refs = {AREA}
        equal("input", true, controller:enqueue(command(w.state, row)))
        fake.tick(0.125)
    end
    equal("commits", 5, w.state.worldRevision)
    equal("facts", 6, #facts)
    equal("time", 500, w.state.clock.worldTimeMs)
    local snapshot = table.clone(w.state)
    snapshot.sessionId = nil
    snapshot.streams = nil
    trace("snapshot", snapshot)
    replayFacts, replayStreams = facts, w.state.streams
end)

-- Each handler may log at most 16 lines per tick.
test("outcomes", function()
    trace("facts", replayFacts)
    trace("streams", replayStreams)
end)

-- Additional scenarios
local step = 0
vise.on_tick(function()
    step += 1
    local case = cases[step]
    if not case then return end
    current = case.name
    vise.log("START " .. current)
    case.run()
    vise.log("PASS " .. current)
    if step == #cases then vise.log("DONE " .. count) end
end)

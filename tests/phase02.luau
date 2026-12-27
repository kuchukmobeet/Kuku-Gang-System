local Catalog = require("@/catalog")

local function mutable(source)
    if type(source) ~= "table" then return source end
    local out = {}
    for key, value in pairs(source) do out[key] = mutable(value) end
    return out
end

local function twoModels()
    local draft = mutable(HARBOR)
    local model = mutable(draft.models[1])
    model.model = "a_first"
    model.looks[2] = {id = "blue", weight = 2, kind = "outfit", outfit = "0xFFFFFFFF", variation = "navy"}
    draft.models[2] = model
    return draft
end

test("catalog", function()
    local input = twoModels()
    input.description = "Two looks"
    input.models[1].hash = "0xF123456789ABCDEF"
    input.models[1].looks[2] = {id = "coat", kind = "pieces", weight = 1, pieces = {
        {model = input.models[1].model, slot = "top", item = "0x12345678", variant = "0x00000000"},
    }}
    local def = assert(Catalog.compile(input))
    local index = Catalog.index(def)
    equal("name", HARBOR.name, def.name)
    equal("description", input.description, def.description)
    equal("color", HARBOR.color, def.color)
    equal("original", 1, def.revision)
    equal("sorted", "a_first", def.models[1].model)
    equal("scoped", "a_first", index.a_first.default.model)
    equal("other", "a_m_y_skater_01", index.a_m_y_skater_01.default.model)
    equal("outfit", "0xFFFFFFFF", index.a_first.looks.blue.outfit)
    equal("variation", "navy", index.a_first.looks.blue.variation)
    equal("hash", "0xF123456789ABCDEF", index.a_m_y_skater_01.entry.hash)
    local saved = assert(Catalog.compile(mutable(def)))
    equal("hash-reload", "0xF123456789ABCDEF", Catalog.index(saved).a_m_y_skater_01.entry.hash)
    equal("pieces", "0x00000000", index.a_m_y_skater_01.looks.coat.pieces[1].variant)
    equal("status", "untested", index.a_first.default.verification)
    equal("source", "custom", index.a_first.default.source)
    equal("build", "unknown", index.a_first.default.build)
    equal("conflicts", 0, #index.a_first.default.conflicts)
    equal("immutable", false, pcall(function() def.models[1].weight = 0 end))
end)

test("validation", function()
    local function invalid(expected, mutate)
        local draft = twoModels()
        mutate(draft, draft.models[1], draft.models[1].looks[1])
        local def, reason = Catalog.compile(draft)
        equal("invalid", nil, def)
        equal("reason", expected, reason)
    end
    invalid("invalid-identity", function(d) d.id = "Bad" end)
    invalid("invalid-display", function(d) d.name = "  " end)
    invalid("invalid-display", function(d) d.color = "red" end)
    invalid("empty-models", function(d) d.models = {} end)
    invalid("empty-looks", function(_, m) m.looks = {} end)
    invalid("duplicate-model", function(_, m) m.model = "a_first" end)
    invalid("duplicate-look", function(_, m, l) m.looks[2] = l end)
    invalid("invalid-default", function(_, m) m.defaultLookId = "blue" end)
    invalid("incompatible-model", function(_, _, l) l.model = "a_first" end)
    invalid("invalid-hash", function(_, m) m.hash = 2^60 end)
    invalid("invalid-hash", function(_, m) m.hash = "0xFF" end)
    invalid("invalid-weight", function(_, m) m.weight = -1 end)
    invalid("invalid-weight", function(_, _, l) l.weight = 0/0 end)
    invalid("invalid-weight", function(_, m) m.weight = math.huge end)
    invalid("invalid-default", function(_, _, l) l.weight = 0 end)
    invalid("invalid-model-total", function(d, m) m.weight = 0 d.models[2].weight = 0 end)
    invalid("invalid-model-total", function(d, m) m.weight = 1e308 d.models[2].weight = 1e308 end)
end)

test("sampling", function()
    local input = twoModels()
    input.models[2].weight = 0
    local def = assert(Catalog.compile(input))
    local initial = Sources.streams(42).appearance
    local choice, after = Catalog.select(def, initial)
    equal("only-model", HARBOR.models[1].model, choice.model)
    equal("only-look", "default", choice.lookId)
    equal("draws", Sources.draw(Sources.draw(initial)).state, after.state)
    local rows = {{weight = 0}, {weight = 1}, {weight = 0}, {weight = 1}}
    equal("zero", true, Catalog.pick(rows, 0) == rows[2])
    equal("boundary", true, Catalog.pick(rows, 0.5) == rows[4])
    equal("missing", nil, Catalog.resolve(def, "missing", "default"))
    equal("missing-look", nil, Catalog.resolve(def, choice.model, "blue"))
    local live, reason = Catalog.select(def, initial, Catalog.liveAllowed)
    equal("live-disabled", nil, live)
    equal("shortfall", "no-eligible-look", reason)
    local filtered = Catalog.select(assert(Catalog.compile(twoModels())), initial,
        function(_, look) return look.id == "blue" end)
    equal("filtered", "navy", filtered.variation)
end)

local Factions = require("@/factions")
local Appearance = require("@/appearance")

local function action(w, verb, options, id)
    return Factions.command(w.state, verb, id or FACTION, options)
end

local function save(w, draft)
    return w:apply(action(w, "save", {draft = draft}, draft.id))
end

local function dressed()
    local draft = mutable(HARBOR)
    draft.models[1].looks[1] = {
        id = "uniform", kind = "outfit", outfit = "0x7fffffff", weight = 1, variation = "teal",
    }
    draft.models[1].defaultLookId = "uniform"
    return draft
end

test("harbor", function()
    local w = setup()
    equal("fixture-revision", 1, HARBOR.revision)
    equal("loaded", true, save(w, HARBOR))
    local def = Factions.find(w.state, FACTION)
    equal("default", "default", Catalog.index(def).a_m_y_skater_01.default.id)
    local initial = w.state.streams.appearance
    equal("assign", true, w:apply(action(w, "assign", {members = {"dock_1"}})))
    local row = Factions.member(w.state, "dock_1")
    local choice = row.data.desired
    equal("source-faction", 1, choice.factionRevision)
    equal("source-model", 1, choice.modelRevision)
    equal("source-look", 1, choice.lookRevision)
    equal("uses-default", true, choice.usesDefault)
    equal("variation", "base", choice.variation)
    equal("draw-count", Sources.draw(Sources.draw(initial)).state, w.state.streams.appearance.state)
    local restored = World.reopen(w:save())
    equal("new-session", false, restored.state.sessionId == w.state.sessionId)
    equal("definition", true, normalize(def) == normalize(Factions.find(restored.state, FACTION)))
    local saved = Factions.member(restored.state, "dock_1")
    equal("member-id", "dock_1", saved.data.memberId)
    equal("faction-id", "custom_harbor", saved.data.desired.factionId)
    equal("model-id", "a_m_y_skater_01", saved.data.desired.model)
    equal("look-id", "default", saved.data.desired.lookId)
    equal("tuple", true, normalize(choice) == normalize(saved.data.desired))
    trace("harbor", {member = saved.data, stream = restored.state.streams.appearance})
    reject(restored, action(restored, "assign", {members = {"dock_1"}}), "already-assigned")
    equal("no-redraw", w.state.streams.appearance.state, restored.state.streams.appearance.state)
    reject(restored, action(w, "reroll", {members = {"dock_1"}}), "wrong-session")
end)

test("copies", function()
    local w, controller, fake = setup()
    local original = Factions.builtins.tideworks
    equal("immutable", false, pcall(function() original.models[1].weight = 2 end))
    reject(w, action(w, "rename", {name = "New"}, "tideworks"), "read-only")
    reject(w, action(w, "delete", {}, "tideworks"), "read-only")
    local lines = {}
    fake.api.ui.text = function(line) table.insert(lines, line) end
    fake.api.ui.button = function(label) return label == "Duplicate Tideworks" end
    fake.menu()
    equal("label", true, table.find(lines, "Tideworks / Untested / Offline only") ~= nil)
    equal("queue", 0, w.state.worldRevision)
    fake.tick(0)
    local copy = Factions.find(w.state, "faction_1")
    equal("editable-copy", "Tideworks copy", copy.name)
    fake.api.ui.button = function(label) return label == "Edit Tideworks copy (faction_1)" end
    fake.menu()
    fake.api.ui.button = function(label) return label == "Save faction" end
    fake.api.ui.slider_float = function() return 8, true end
    fake.menu()
    fake.tick(0)
    equal("changed", 8, Factions.find(w.state, "faction_1").models[1].weight)
    equal("unchanged", 1, original.models[1].weight)
    equal("native-count", 0, fake.calls)
    equal("rename", true, w:apply(action(w, "rename", {name = "East Dock"}, "faction_1")))
    local reopened = World.reopen(w:save())
    equal("copy-saved", "East Dock", Factions.find(reopened.state, "faction_1").name)
    equal("still-same-id", "faction_1", Factions.find(reopened.state, "faction_1").id)
    equal("external", nil, reopened.state.records.tideworks)
    equal("candidate", true, original.description ~= Factions.builtins.ember_lane.description)
    equal("disabled", nil, Catalog.select(original, w.state.streams.appearance, Catalog.liveAllowed))
    equal("draft-cleared", nil, controller.draft)
end)

test("drafts", function()
    local w, controller, fake = setup()
    equal("new-draft", true, controller:editFaction(FACTION, HARBOR))
    equal("save", true, controller:saveFaction())
    fake.tick(0)
    local current = w.state
    controller:editFaction(FACTION)
    controller.draft.models = {}
    controller.draft.name = "Unfinished"
    equal("queued", true, controller:saveFaction())
    fake.tick(0)
    equal("rejected", "empty-models", controller.issue)
    equal("still-current", true, current == w.state)
    equal("prior-revision", 1, Factions.find(w.state, FACTION).revision)
    equal("draft-kept", "Unfinished", controller.draft.name)
    equal("draft-empty", 0, #controller.draft.models)
    controller.draft.models = mutable(HARBOR.models)
    controller:saveFaction()
    fake.tick(0)
    equal("retry", 2, Factions.find(w.state, FACTION).revision)
    reject(w, action(w, "save", {draft = HARBOR}), "stale-draft")
    local bypass = edit(FACTION, 2)
    bypass.kind = "faction"
    reject(w, command(w.state, bypass), "protected-kind")
end)

test("refresh", function()
    local w, controller = setup()
    local jobs = controller.appearance
    equal("save", true, save(w, dressed()))
    equal("assign", true, w:apply(action(w, "assign", {members = {"a", "b"}})))
    local a, b = jobs:queue("a"), jobs:queue("b")
    equal("queue-once", nil, jobs:queue("a"))
    local nextDef = mutable(Factions.find(w.state, FACTION))
    nextDef.models[1].looks[1].variation = "orange"
    nextDef.models[1].looks[1].revision += 1
    equal("edit", true, save(w, nextDef))
    equal("pinned", "teal", Factions.member(w.state, "a").data.desired.variation)
    local before = w.state.streams.appearance.state
    reject(w, action(w, "refresh", {members = {"a", "absent"}}), "wrong-member")
    equal("refresh", true, w:apply(action(w, "refresh", {members = {"a"}})))
    local revised = Factions.member(w.state, "a").data
    equal("selected", "orange", revised.desired.variation)
    equal("new-source", 2, revised.desired.factionRevision)
    equal("new-look", 2, revised.desired.lookRevision)
    equal("generation", 2, revised.generation)
    equal("untouched", "teal", Factions.member(w.state, "b").data.desired.variation)
    equal("no-draw", before, w.state.streams.appearance.state)
    equal("cancelled", nil, jobs.pending.a)
    local fresh = jobs:queue("a")
    equal("old-refused", false, jobs:complete(a, "applied"))
    equal("new-intact", true, fresh == jobs.pending.a)
    equal("fallback", true, jobs:complete(fresh, "model-default"))
    equal("named", "Original model appearance", jobs.applied.a.fallback)
    equal("desired", "uniform", Factions.member(w.state, "a").data.desired.lookId)
    equal("other-job", true, jobs:complete(b, "applied"))
    equal("other-applied", "uniform", jobs.applied.b.lookId)
    equal("reroll", true, w:apply(action(w, "reroll", {members = {"a"}})))
    equal("new-draw", true, w.state.streams.appearance.state ~= before)
    equal("old-result-gone", nil, jobs.applied.a)
end)

test("replacement", function()
    local w = setup()
    equal("create", true, save(w, HARBOR))
    equal("assign", true, w:apply(action(w, "assign", {members = {"a", "b"}})))
    reject(w, action(w, "delete"), "in-use")
    reject(w, action(w, "delete", {replacementId = "tideworks"}), "missing-model")
    equal("copy", true, w:apply(action(w, "duplicate")))
    local revision = w.state.worldRevision
    local ok, facts = w:apply(action(w, "delete", {replacementId = "faction_1"}))
    equal("replacement", true, ok)
    equal("one-batch", revision + 1, w.state.worldRevision)
    equal("events", 3, #facts)
    equal("deleted", true, facts[3].removed)
    equal("removed", nil, Factions.find(w.state, FACTION))
    for _, id in ipairs({"a", "b"}) do
        local row = Factions.member(w.state, id)
        equal("ref", "faction_1", row.refs[1])
        equal("pin", "faction_1", row.data.desired.factionId)
    end
    reject(w, action(w, "save", {draft = HARBOR}), "reserved-id")
    local dependent = edit("zone")
    dependent.refs = {"faction_1"}
    equal("linked", true, w:apply(command(w.state, dependent)))
    equal("second", true, w:apply(action(w, "duplicate", {}, "faction_1")))
    reject(w, action(w, "delete", {replacementId = "faction_2"}, "faction_1"), "unsupported-reference")
    equal("unreferenced", true, w:apply(action(w, "delete", {}, "faction_2")))
end)

local function clothing(slot)
    local draft = mutable(HARBOR)
    local model = draft.models[1]
    model.allowedSlots = {"top", "hat"}
    model.hash = "0xFEDCBA9876543210"
    model.looks[1] = {
        id = "default", kind = "pieces", weight = 1, source = "offline fixture", build = "1.0.2.1",
        pieces = {{model = model.model, slot = slot, item = "0xFFAB00CD", variant = "0x00000001"}},
    }
    return draft
end

test("wardrobe", function()
    local w, controller = setup()
    local jobs = controller.appearance
    equal("save", true, save(w, clothing("top")))
    equal("assign", true, w:apply(action(w, "assign", {members = {"a"}})))
    local body = {head = "face", hair = "waves", skin = "skin", eyes = "eyes", body = "body", top = "old"}
    local job = assert(jobs:queue("a", body))
    body.head = "edited"
    equal("copied", "face", job.body.head)
    equal("old-clothes", nil, job.body.top)
    equal("immutable", false, pcall(function() job.body.hair = "other" end))
    for slot in pairs(Catalog.body) do equal("protected", true, job.body[slot] ~= nil) end
    equal("hash", "0xFEDCBA9876543210", Factions.member(World.reopen(w:save()).state, "a").data.desired.hash)
    equal("observed", true, jobs:complete(job, "unknown"))
    equal("unknown", nil, jobs.applied.a.lookId)
    equal("no-false-fallback", nil, jobs.applied.a.fallback)
    local function invalid(expected, mutate)
        local draft = clothing("top")
        local look = draft.models[1].looks[1]
        mutate(look, look.pieces[1])
        local def, reason = Catalog.compile(draft)
        equal("blocked", nil, def)
        equal("reason", expected, reason)
        local desired = mutable(job.desired)
        mutate(desired.look, desired.look.pieces[1])
        local pending, issue = Appearance.preflight(desired)
        equal("not-scheduled", nil, pending)
        equal("preflight", expected, issue)
    end
    invalid("missing-variant", function(_, p) p.variant = nil end)
    invalid("incompatible-slot", function(_, p) p.slot = "skin" end)
    invalid("incompatible-slot", function(_, p) p.slot = "legs" end)
    invalid("incompatible-slot", function(l, p) l.pieces[2] = p end)
    invalid("incompatible-piece", function(_, p) p.model = "other" end)
    invalid("slot-conflict", function(l) l.conflicts = {"top"} end)
end)

test("attachments", function()
    local w, controller = setup()
    local jobs = controller.appearance
    local draft = clothing("hat")
    equal("stored-offline", true, save(w, draft))
    equal("assign", true, w:apply(action(w, "assign", {members = {"hat"}})))
    local job, reason = jobs:queue("hat")
    equal("no-accessory", nil, job)
    equal("accessory", "accessories-disabled", reason)
    local nextDef = mutable(Factions.find(w.state, FACTION))
    local look = nextDef.models[1].looks[1]
    look.pieces[1].slot = "top"
    look.cosmeticProp = {id = "test_bag", verification = "verified"}
    equal("update", true, save(w, nextDef))
    equal("new-member", true, w:apply(action(w, "assign", {members = {"bag"}})))
    local attachment, issue = jobs:queue("bag")
    equal("no-prop", nil, attachment)
    equal("prop", "attachment-disabled", issue)
    equal("no-work", nil, next(jobs.pending))
    equal("default-budget", nil, jobs:reserveProp("bag"))
    local budget = Appearance.new(w, 1)
    local token = assert(budget:reserveProp("bag"))
    equal("consumed", 1, budget.propCount)
    equal("full", nil, budget:reserveProp("hat"))
    equal("wrong-owner", false, budget:releaseProp("hat", token))
    equal("release", true, budget:releaseProp("bag", token))
    equal("reused", true, budget:reserveProp("bag") ~= nil)
    equal("late-release", false, budget:releaseProp("bag", token))
    equal("occupied", 1, budget.propCount)
end)

test("atomicity", function()
    local w = setup()
    equal("created", true, save(w, HARBOR))
    equal("first", true, w:apply(action(w, "assign", {members = {"a"}})))
    local second = dressed()
    equal("new-default", true, save(w, second))
    equal("second", true, w:apply(action(w, "assign", {members = {"b"}})))
    local replacement = mutable(HARBOR)
    replacement.id = "other"
    equal("replacement", true, save(w, replacement))
    local before = w.state
    reject(w, action(w, "delete", {replacementId = "other"}), "missing-look")
    equal("no-partial-migration", FACTION, Factions.member(w.state, "a").data.desired.factionId)
    reject(w, action(w, "refresh", {members = {"b", "a"}}), "missing-look")
    reject(w, action(w, "reroll", {members = {"a", "missing"}}), "wrong-member")
    equal("no-draw", before.streams.appearance.state, w.state.streams.appearance.state)
    equal("retained", "default", Factions.member(w.state, "a").data.desired.lookId)
    equal("new-assignment", "uniform", Factions.member(w.state, "b").data.desired.lookId)
    equal("reroll", true, w:apply(action(w, "reroll", {members = {"a"}})))
    equal("switched", "uniform", Factions.member(w.state, "a").data.desired.lookId)
end)

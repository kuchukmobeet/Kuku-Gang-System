local Profiles = require("@/profiles")
local regular = "harbor_regular"
local visualId, aiId = "harbor_regular_look", "regular_profile"
local support = {minHealth = 1, maxHealth = 200, readback = true, temporaryActivity = true}

local function issue(w, actionId, fields)
    local cmd = table.clone(fields or {})
    cmd.worldId, cmd.sessionId = w.state.worldId, w.state.sessionId
    cmd.expectedWorldRevision = w.state.worldRevision
    cmd.action = actionId
    return cmd
end

local function original(faction, caps)
    local w = World.new("harbor", SEED, nil, caps)
    assert(save(w, faction or HARBOR))
    assert(w:apply(Territories.command(w.state, COURTYARD)))
    return w
end

local function patchWorld(w, patch)
    return w:apply(issue(w, "member-patch", {patch = patch or PATCHES}))
end

local function uniformPool()
    local faction = mutable(HARBOR)
    local looks = faction.models[1].looks
    looks[1].features = {"blue_jacket"}
    looks[2] = {id = "cap", kind = "outfit", outfit = "0x12345678", features = {"blue_jacket","cap"}, weight = 2}
    looks[3] = {id = "plain", kind = "outfit", outfit = "0x12345679", features = {"cap"}, weight = 1}
    return faction
end

test("member-patch", function()
    local w = original()
    local before = w.state
    for _, key in ipairs({"factionPatch", "territoryPatch"}) do
        local patch = mutable(PATCHES)
        patch[key].expectedRevision = 2
        reject(w, issue(w, "member-patch", {patch = patch}), "stale-patch")
    end
    local ok, facts = patchWorld(w)
    equal("patch", true, ok)
    equal("four-records", 4, #facts)
    equal("one-update", before.worldRevision + 1, w.state.worldRevision)
    local def = Factions.find(w.state, FACTION)
    local area = w.state.records[AREA].data
    equal("faction", 2, def.revision)
    equal("territory", 2, area.revision)
    equal("anchors", true, normalize(area.spawnAnchors) == normalize(COURTYARD.spawnAnchors))
    equal("composition", 6, area.population.composition[1].count)
    equal("member-type", regular, def.memberTypes[1].id)
    reject(w, issue(w, "member-patch", {patch = PATCHES}), "stale-patch")
    local pins = {factionId = FACTION, factionRevision = 2, memberTypeId = regular,
        npcPresetId = visualId, npcRevision = 1, aiTypeId = aiId, aiRevision = 1}
    local info = assert(Profiles.resolve(w.state, def, regular, area, pins))
    equal("visual", visualId, info.visual.id)
    equal("ai", aiId, info.ai.id)
    for _, key in ipairs({"npcRevision", "aiRevision", "factionRevision"}) do
        local stale = table.clone(pins)
        stale[key] += 1
        equal("reject-pin", nil, Profiles.resolve(w.state, def, regular, area, stale))
    end
    equal("rename", true, w:apply(action(w, "rename", {name = "New Harbor"})))
    equal("type-kept", regular, Factions.find(w.state, FACTION).memberTypes[1].id)
end)

test("profiles", function()
    local ai = mutable(PATCHES.aiTypes[1])
    ai.behaviorProfileId = nil
    local vanilla = assert(Profiles.ai(ai))
    equal("vanilla", "vanilla_default", vanilla.behaviorProfileId)
    equal("inherited", nil, vanilla.maxHealth)
    equal("accuracy-absent", nil, vanilla.accuracy)
    ai.accuracy = 0.5
    local _, problem = Profiles.ai(ai, support)
    equal("accuracy-off", "accuracy-disabled", problem)
    ai.accuracy = nil
    ai.maxHealth = 150
    equal("missing-initial", nil, Profiles.ai(ai, support))
    ai.initialHealth = 120
    equal("unverified", nil, Profiles.ai(ai))
    equal("no-readback", nil, Profiles.ai(ai, {maxHealth = 200}))
    equal("maximum", 150, Profiles.ai(ai, support).maxHealth)
    equal("initial", 120, Profiles.ai(ai, support).initialHealth)
    for _, bad in ipairs({0, -1, 3.5, 151, math.huge}) do
        ai.initialHealth = bad
        equal("invalid-health", nil, Profiles.ai(ai, support))
    end
    ai.initialHealth, ai.maxHealth = 50, 201
    equal("too-high", nil, Profiles.ai(ai, support))
    ai.initialHealth, ai.maxHealth = nil, nil
    ai.behaviorProfileId = "temporary_activity"
    ai.activityId, ai.durationMs = "watch", 500
    equal("unsupported", nil, Profiles.ai(ai))
    equal("supported", 500, Profiles.ai(ai, support).durationMs)
    ai.durationMs = 0
    equal("invalid-duration", nil, Profiles.ai(ai, support))
end)

test("recognition", function()
    local w = original(uniformPool())
    local patch = mutable(PATCHES)
    local visual = patch.npcPresets[1]
    visual.requiredFeatures = {"blue_jacket"}
    visual.variationIds = {"plain"}
    reject(w, issue(w, "member-patch", {patch = patch}), "missing-feature")
    visual.variationIds = {"cap", "cap"}
    reject(w, issue(w, "member-patch", {patch = patch}), "invalid-features")
    visual.variationIds = {"missing"}
    reject(w, issue(w, "member-patch", {patch = patch}), "missing-look")
    visual.variationIds = {"cap"}
    assert(patchWorld(w, patch))
    local info = Profiles.resolve(w.state, Factions.find(w.state, FACTION), regular)
    equal("approved", 2, #info.choices)
    local localArea = mutable(w.state.records[AREA].data)
    localArea.population.modelPool = {{model = visual.model, lookId = "default"}}
    reject(w, Territories.command(w.state, localArea), "territory-restriction")
    local change = mutable(visual)
    change.lookId, change.variationIds = "plain", {}
    reject(w, issue(w, "profile-save", {kind = "visual", draft = change}), "missing-feature")
    equal("visual-kept", 1, Profiles.get(w.state, "visual", visualId).revision)
end)

test("composition", function()
    local w = original()
    for _, value in ipairs({-1, 1.5}) do
        local patch = mutable(PATCHES)
        patch.territoryPatch.composition[1].count = value
        reject(w, issue(w, "member-patch", {patch = patch}), "invalid-count")
    end
    local patch = mutable(PATCHES)
    local rows = patch.territoryPatch.composition
    rows[1].count = 5
    reject(w, issue(w, "member-patch", {patch = patch}), "composition-total")
    rows[2] = {memberTypeId = regular, count = 1}
    reject(w, issue(w, "member-patch", {patch = patch}), "invalid-count")
    rows[2].memberTypeId = "other"
    reject(w, issue(w, "member-patch", {patch = patch}), "missing-member-type")
    equal("rolled-back", nil, Profiles.get(w.state, "visual", visualId))
    assert(patchWorld(w))
    local changed = mutable(w.state.records[AREA].data)
    changed.population.target = 4
    reject(w, Territories.command(w.state, changed), "composition-total")
end)

local Members = require("@/members")
local function order(w, name, fields)
    return Members.command(w.state, name, AREA, fields)
end

local function populated(faction, patch, caps)
    local w = original(faction, caps)
    assert(patchWorld(w, patch))
    assert(w:reconcileNext())
    return w
end

local function resize(w, n)
    local draft = mutable(w.state.records[AREA].data)
    draft.population.target = n
    draft.population.composition[1].count = n
    assert(w:apply(Territories.command(w.state, draft)))
    return w:reconcileNext()
end

local newest = {members = {"member_5", "member_6"}, claim = "patrol"}
local survivorSnapshot
test("population", function()
    local w = populated()
    equal("created", 6, w.state.counters.member)
    for n = 1, 6 do
        local person = w.state.records["member_" .. n].data
        equal("home", AREA, person.homeTerritoryId)
        equal("faction", FACTION, person.factionId)
        equal("type", regular, person.memberTypeId)
        equal("npc", 1, person.npcRevision)
        equal("ai", 1, person.aiRevision)
        equal("faction-pin", 2, person.factionRevision)
    end
    assert(w:apply(order(w, "claim", newest)))
    local ok, facts = resize(w, 4)
    equal("resized", true, ok)
    equal("first-out", "member_4", facts[1].id)
    equal("second-out", "member_3", facts[2].id)
    equal("retired", "retired", w.state.records.member_3.data.status)
    equal("protected", "patrol", w.state.records.member_6.data.claim)
    equal("protected-status", "eligible", w.state.records.member_5.data.status)
    equal("resolved", 4, w.state.records[AREA].data.population.composition[1].count)
    survivorSnapshot = w:save()
end)

test("resident-reload", function()
    local w = World.reopen(survivorSnapshot)
    local initial = w.state
    for _ = 1, 2 do
        local ok, facts = w:apply(order(w, "reconcile"))
        equal("repeat", true, ok)
        equal("no-facts", 0, #facts)
        equal("unchanged", true, initial == w.state)
    end
    local ids, selections = {}, {}
    for n = 1, 6 do
        local data = w.state.records["member_" .. n].data
        if data.status == "eligible" then
            table.insert(ids, data.id)
            table.insert(selections, {data.model, data.lookId, data.variation, data.claim or "free"})
        end
    end
    equal("survivors", 4, #ids)
    equal("preserved", "member_1,member_2,member_5,member_6", table.concat(ids, ","))
    equal("stream", survivorSnapshot.streams.appearance.state, w.state.streams.appearance.state)
    trace("residents", {ids = ids, looks = selections, counter = w.state.counters.member, stream = w.state.streams.appearance})
    assert(resize(w, 6))
    equal("reuse", 6, w.state.counters.member)
    equal("retained", "eligible", w.state.records.member_4.data.status)
    equal("no-reroll", initial.streams.appearance.state, w.state.streams.appearance.state)
end)

test("claims", function()
    local w = World.reopen(survivorSnapshot)
    reject(w, order(w, "claim", {members = {"member_1","member_5"}, claim = "event"}), "claim-conflict")
    equal("atomic", nil, w.state.records.member_1.data.claim)
    assert(resize(w, 1))
    equal("deferred", true, w.state.records.member_6.data.deferred)
    equal("still-held", "eligible", w.state.records.member_6.data.status)
    reject(w, order(w, "release", {members = {"member_6"}, claim = "other"}), "wrong-claim")
    assert(w:apply(order(w, "release", newest)))
    equal("queued", true, w.state.pending[AREA])
    local controller = UI.new(w, Host.new(Fake.new().api))
    controller:tick(0)
    equal("serviced", nil, w.state.pending[AREA])
    equal("released-retired", "retired", w.state.records.member_6.data.status)
    equal("released-kept", "eligible", w.state.records.member_5.data.status)
end)

test("logical", function()
    local w = populated()
    local runtime = Territories.new(3)
    local tickets = w:placeResidents(runtime, COURTYARD.boundary.center, 6)
    equal("three-slots", 3, #tickets)
    local report = Members.report(w.state, AREA, runtime.ledger)
    equal("requested", 6, report.requested)
    equal("pending", 3, report.pending)
    equal("unplaced", 3, report.unplaced)
    runtime.ledger:update(tickets[1], "active")
    runtime.ledger:update(tickets[2], "uncertain")
    runtime.ledger:update(tickets[3], "retiring")
    assert(w:apply(order(w, "claim", newest)))
    report = Members.report(w.state, AREA, runtime.ledger)
    equal("reserved", 2, report.reserved)
    equal("active", 1, report.active)
    equal("unknown", 1, report.unknown)
    equal("retiring", 1, report.retiring)
    equal("no-duplicates", 0, #w:placeResidents(runtime, COURTYARD.boundary.center, 6))
    assert(w:apply(order(w, "reconcile")))
    equal("still-six", 6, w.state.counters.member)
end)

test("transfer", function()
    local w = populated()
    assert(w:apply(action(w, "duplicate")))
    assert(w:apply(order(w, "transfer", {owner = "faction_1"})))
    local report = Members.report(w.state, AREA)
    equal("mapping-missing", "mapping-required", report.issue)
    equal("pending", 0, #report.roster)
    equal("original", FACTION, w.state.records.member_1.data.factionId)
    local mapping = {{memberTypeId = regular, count = 6}}
    reject(w, order(w, "transfer", {owner = "tideworks", composition = mapping}), "missing-member-type")
    assert(w:apply(order(w, "transfer", {owner = "faction_1", composition = mapping})))
    assert(w:reconcileNext())
    equal("retired", "retired", w.state.records.member_1.data.status)
    equal("not-remapped", FACTION, w.state.records.member_1.data.factionId)
    equal("new-owner", "faction_1", w.state.records.member_7.data.factionId)
    equal("different-ids", 12, w.state.counters.member)
end)

test("history", function()
    local w = World.reopen(survivorSnapshot)
    assert(w:apply(order(w, "death", {members = {"member_1"}})))
    assert(w:reconcileNext())
    local restored = World.reopen(w:save())
    equal("history", "death", restored.state.records.member_1.data.outcome)
    equal("reuse-before-allocation", 6, restored.state.counters.member)
    equal("reuse-earliest", "eligible", restored.state.records.member_3.data.status)
    local broken = table.clone(restored:save())
    local rows = table.clone(broken.records)
    local faction = table.clone(rows[FACTION])
    local data = table.clone(faction.data)
    data.memberTypes = table.freeze({})
    faction.data = table.freeze(data)
    rows[FACTION] = table.freeze(faction)
    broken.records = table.freeze(rows)
    local affected = World.reopen(table.freeze(broken))
    local report = Members.report(affected.state, AREA)
    equal("blocked-id", "missing-member-type", report.blocked.member_2)
    equal("pin-retained", regular, affected.state.records.member_2.data.memberTypeId)
    equal("no-substitution", 0, #report.roster)
    reject(affected, order(affected, "reconcile"), "missing-member-type")
end)

test("pinned", function()
    local w = original(uniformPool())
    local patch = mutable(PATCHES)
    patch.npcPresets[1].requiredFeatures = {"blue_jacket"}
    assert(patchWorld(w, patch))
    assert(w:reconcileNext())
    local before = w.state.records.member_1
    local draft = mutable(patch.npcPresets[1])
    draft.lookId = "cap"
    local change = {kind = "visual", draft = draft}
    assert(w:apply(issue(w, "profile-save", change)))
    reject(w, issue(w, "profile-save", change), "stale-profile")
    equal("same-record", true, before == w.state.records.member_1)
    equal("old-pin", 1, before.data.npcRevision)
    equal("old-look", "default", before.data.lookId)
    reject(w, action(w, "reroll", {members = {"member_1"}}), "managed-member")
    assert(w:apply(order(w, "refresh-member", {members = {"member_1"}})))
    equal("new-look", "cap", w.state.records.member_1.data.lookId)
    equal("appearance", "cap", Factions.member(w.state, "member_1").data.desired.lookId)
    equal("new-pin", 2, w.state.records.member_1.data.npcRevision)
    equal("sibling", "default", w.state.records.member_2.data.lookId)
    equal("sibling-pin", 1, w.state.records.member_2.data.npcRevision)
end)

test("migration", function()
    local w = original()
    assert(w:apply(order(w, "reconcile")))
    local before = w.state.streams.appearance.state
    equal("untyped", nil, w.state.records.member_1.data.memberTypeId)
    assert(patchWorld(w))
    assert(w:reconcileNext())
    equal("migrated", regular, w.state.records.member_1.data.memberTypeId)
    equal("same-count", 6, w.state.counters.member)
    equal("same-stream", before, w.state.streams.appearance.state)
end)

local function confirmed(w, adapter)
    local runtime = Territories.new(1)
    local tickets = w:placeResidents(runtime, COURTYARD.boundary.center, 1)
    local ticket = tickets[1]
    assert(runtime.ledger:update(ticket, "active"))
    adapter.owner = ticket
    return w:attributes(runtime.ledger, adapter), ticket, runtime
end

local function adapterForTest()
    local host = {writes = {}, health = 75, maximum = 100, activity = "vanilla"}
    function host.owns(ticket) return ticket == host.owner end
    function host.setMaximum(_, n)
        table.insert(host.writes, "maximum")
        host.maximum = n
        return true
    end
    function host.getMaximum() return host.maximum end
    function host.setHealth(_, n)
        table.insert(host.writes, "health")
        if host.refuse then return false end
        host.health = n
        return true
    end
    function host.getHealth() return host.health end
    function host.getActivity() return host.activity end
    function host.setActivity(_, id)
        table.insert(host.writes, id)
        host.activity = id
        return true
    end
    return host
end

local function customized()
    local patch = mutable(PATCHES)
    local ai = patch.aiTypes[1]
    ai.maxHealth, ai.initialHealth = 150, 115
    ai.behaviorProfileId, ai.activityId, ai.durationMs = "temporary_activity", "watch", 500
    return populated(nil, patch, support)
end

test("health", function()
    local w, host = customized(), adapterForTest()
    local control, ticket = confirmed(w, host)
    local before = w.state.records.member_1.data
    equal("unknown", "unknown", before.health.status)
    equal("max", 150, before.ai.maxHealth)
    equal("initial", 115, before.ai.initialHealth)
    equal("initialized", true, control:health(ticket, "initialize"))
    equal("order", "maximum,health", table.concat(host.writes, ","))
    equal("once", false, control:health(ticket, "initialize"))
    host.health = 63
    equal("observed", true, control:health(ticket, "observe"))
    equal("confirmed", 63, w.state.records.member_1.data.health.observed)
    equal("no-reset", false, control:health(ticket, "restore"))
    equal("unmodified", 63, host.health)
    local restored = World.reopen(w:save(), nil, support)
    local fresh, replacement = confirmed(restored, host)
    host.health = 100
    equal("restored", true, fresh:health(replacement, "restore"))
    equal("wounded", 63, host.health)
    equal("old-ticket", false, fresh:health(ticket, "restore"))
    host.health = nil
    equal("read-failure", false, fresh:health(replacement, "observe"))
    equal("unknown-preserved", "unknown", restored.state.records.member_1.data.health.status)
    equal("no-fabrication", nil, restored.state.records.member_1.data.health.observed)
    equal("blocked", false, fresh:health(replacement, "restore"))
    equal("no-more-writes", 4, #host.writes)
end)

test("attribute-failure", function()
    local w, host = customized(), adapterForTest()
    local control, ticket, runtime = confirmed(w, host)
    host.refuse = true
    equal("failed", false, control:health(ticket, "initialize"))
    equal("diagnostic", "health-write-failed", control.diagnostics.member_1)
    local data = w.state.records.member_1.data
    equal("confirmed-max", 150, data.health.observedMax)
    equal("unknown-current", "unknown", data.health.status)
    equal("suspended", true, data.health.suspended)
    equal("no-retry", false, control:health(ticket, "initialize"))
    equal("attempts", 2, #host.writes)
    equal("bound", 1, runtime.ledger.count)
    equal("same-ticket", true, runtime.ledger.bindings.member_1.ticket == ticket)
    equal("no-respawn", 0, #w:placeResidents(runtime, COURTYARD.boundary.center, 1))
    equal("reconciled", true, control:health(ticket, "reconcile"))
    equal("preserved", 75, w.state.records.member_1.data.health.observed)
    equal("no-write-on-reconcile", 2, #host.writes)
    host.owner = nil
    equal("unverified", false, control:health(ticket, "observe"))
    equal("identity-failed", "unverified-binding", control.diagnostics.member_1)
end)

test("behavior", function()
    local w, host = populated(), adapterForTest()
    local control, ticket = confirmed(w, host)
    equal("inherited", true, control:start(ticket))
    equal("default-health", true, control:health(ticket, "initialize"))
    equal("no-writes", 0, #host.writes)
    local adjusted = customized()
    local overlay, active = confirmed(adjusted, host)
    equal("start", true, overlay:start(active))
    equal("no-repeat", false, overlay:start(active))
    adjusted:advance(0.499, true)
    overlay:tick()
    equal("not-yet", "watch", host.activity)
    adjusted:advance(0.001, true)
    overlay:tick()
    equal("restored", "vanilla", host.activity)
    overlay:start(active)
    equal("interrupted", true, overlay:interrupt(active))
    equal("resume", "vanilla", host.activity)
    overlay:start(active)
    host.activity = "combat"
    local countBefore = #host.writes
    overlay:interrupt(active)
    equal("external", "combat", host.activity)
    equal("no-reissue", countBefore, #host.writes)
    equal("inactive", nil, next(overlay.overrides))
end)

test("member-menu", function()
    local w = original()
    local fake = Fake.new()
    local host = Host.new(fake.api)
    local controller = UI.new(w, host)
    host:attach(controller)
    local lines = {}
    fake.api.ui.text = function(line) lines[line] = true end
    fake.api.ui.button = function(text) return text == "Create regulars " .. AREA end
    fake.menu()
    equal("queued", 1, #controller.queue)
    equal("deferred", nil, w.state.counters.member)
    fake.tick(0)
    equal("six", 6, w.state.counters.member)
    equal("default", "vanilla_default", w.state.records.member_1.data.ai.behaviorProfileId)
    fake.api.ui.button = function() return false end
    fake.menu()
    equal("visible", true, lines["Health inherited"])
    equal("visual", "custom_harbor_regular", Profiles.get(w.state, "visual", "custom_harbor_regular").id)
    equal("separate-ai", "custom_harbor_regular", Profiles.get(w.state, "ai", "custom_harbor_regular").id)
    fake.api.ui.button = function(text) return text == "Edit territory " .. AREA end
    fake.menu()
    fake.api.ui.button = function(text) return text == "Save territory" end
    fake.api.ui.slider_int = function() return 4, true end
    fake.menu()
    fake.tick(0)
    equal("updated", 4, w.state.records[AREA].data.population.target)
    equal("count", 4, w.state.records[AREA].data.population.composition[1].count)
    equal("retired", "retired", w.state.records.member_6.data.status)
    equal("no-writes", 0, fake.calls)
end)

test("ambiguous", function()
    local w = original()
    assert(w:apply(order(w, "reconcile")))
    local patch = mutable(PATCHES)
    local extra = mutable(patch.factionPatch.memberTypes[1])
    extra.id = "second"
    patch.factionPatch.memberTypes[2] = extra
    patch.territoryPatch.composition[1].count = 3
    patch.territoryPatch.composition[2] = {memberTypeId = "second", count = 3}
    assert(patchWorld(w, patch))
    reject(w, order(w, "reconcile"), "ambiguous-type")
    equal("no-untyped-dispatch", 0, #Members.report(w.state, AREA).roster)
    equal("report-once", false, w:reconcileNext())
    equal("no-busy-retry", true, w:reconcileNext())
    local assignments = {}
    for n = 1, 6 do assignments["member_" .. n] = if n <= 3 then regular else "second" end
    assert(w:apply(order(w, "reconcile", {assignments = assignments})))
    equal("explicit", "second", w.state.records.member_4.data.memberTypeId)
    equal("retained", 6, w.state.counters.member)
end)

test("approved-variation", function()
    local patch = mutable(PATCHES)
    patch.npcPresets[1].variationIds = {"cap"}
    patch.npcPresets[1].requiredFeatures = {"blue_jacket"}
    local w = populated(uniformPool(), patch)
    local draws = w.state.streams.appearance.state
    for i = 1, 6 do
        local selection = Factions.member(w.state, "member_" .. i).data.desired
        equal("approved", true, selection.lookId == "default" or selection.lookId == "cap")
        equal("feature", "blue_jacket", selection.look.features[1])
    end
    local restored = World.reopen(w:save())
    assert(restored:apply(order(restored, "reconcile")))
    equal("no-variation-redraw", draws, restored.state.streams.appearance.state)
    equal("same-selection", true, w.state.records.member_1 == restored.state.records.member_1)
end)

test("population-batch", function()
    local w = original()
    assert(patchWorld(w))
    local area = mutable(w.state.records[AREA].data)
    area.population.target, area.population.composition[1].count = 9, 9
    area.windows = {{profile = "night", startMinute = 1200, endMinute = 200, target = 2}}
    assert(w:apply(Territories.command(w.state, area)))
    assert(w:reconcileNext())
    equal("per-update", 8, w.state.counters.member)
    equal("pending", true, w.state.pending[AREA])
    local restored = World.reopen(w:save())
    assert(restored:reconcileNext())
    equal("ninth", 9, restored.state.counters.member)
    equal("done", nil, restored.state.pending[AREA])
    local runtime = Territories.new(9)
    local _, report = restored:placeResidents(runtime, COURTYARD.boundary.center, 6, nil, nil, {minute = 100})
    equal("fixed", "fixed-composition", runtime.watches[AREA].profile)
    equal("unplaced", 3, report[AREA].unplaced)
    assert(restored:apply(order(restored, "death", {members = {"member_1"}})))
    assert(restored:reconcileNext())
    equal("new-id", 10, restored.state.counters.member)
    equal("historic", "death", restored.state.records.member_1.data.outcome)
end)

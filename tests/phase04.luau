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

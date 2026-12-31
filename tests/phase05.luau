local Storage = require("@/storage")
local Checkpoint = require("@/checkpoint")
local RecordsForStorage = require("@/records")
local sampleBank

test("encoding", function()
    local w = World.reopen(survivorSnapshot)
    w:advance(0.00225, true)
    local bank, size = Checkpoint.pack(w.state, "Harbor", 10)
    equal("packed", "table", type(bank))
    equal("no-session", nil, bank.sessionId)
    equal("depth", true, size.depth <= 8)
    equal("nodes", true, size.nodes <= 1024)
    equal("deep-parts", true, #bank.parts > 0)
    equal("reserved", "table", type(bank.pendingDecisions))
    equal("version", 2, bank.schemaVersion)
    equal("sequence", 10, bank.checkpointSeq)
    sampleBank = bank
    local contaminated = table.clone(w.state)
    contaminated.records = {bad = {pedHandle = 123}}
    equal("exclude-handles", nil, Checkpoint.pack(contaminated, "Bad", 1))
    contaminated.records = {bad = {execute = function() end}}
    equal("exclude-closures", nil, Checkpoint.pack(contaminated, "Bad", 1))
end)

test("decoding", function()
    local decoded, issue = Checkpoint.unpack(sampleBank, "harbor")
    if not decoded then equal("decoded", "ok", issue) end
    equal("carry", 0.25, decoded.clock.carryMs)
    equal("time", 2, decoded.clock.worldTimeMs)
    equal("revision", survivorSnapshot.worldRevision, decoded.worldRevision)
    equal("restored", true, Storage.same(survivorSnapshot.records, decoded.records))
    equal("stream", true, Storage.same(survivorSnapshot.streams, decoded.streams))
    equal("claims", "patrol", decoded.records.member_5.data.claim)
    equal("owner", FACTION, decoded.owners[AREA])
    equal("empty-list", true, RecordsForStorage.list(decoded.records[AREA].data.routes))
    equal("immutable", false, pcall(function() decoded.records.member_1.data.id = "x" end))
end)

test("storage-limits", function()
    local nested = 1
    for _ = 1, 8 do nested = {nested} end
    equal("limit-depth", 8, Storage.measure(nested).depth)
    equal("too-deep", nil, Storage.measure({nested}))
    equal("nodes", 1024, Storage.measure(table.create(1023, true)).nodes)
    equal("too-many", nil, Storage.measure(table.create(1024, true)))
    equal("dense", 7, Storage.measure({1,2,3}).bytes)
    equal("empty", 2, Storage.measure({}).bytes)
    equal("omitted", 2, Storage.measure({optional = nil}).bytes)
    equal("sparse", nil, Storage.measure({[2] = 1}))
    equal("mixed", nil, Storage.measure({1, k = 1}))
    equal("nonfinite", nil, Storage.measure(0/0))
    equal("infinite", nil, Storage.measure(math.huge))
    equal("function", nil, Storage.measure(print))
    equal("nul", nil, Storage.measure("a\0b"))
    equal("limit-string", 16386, Storage.measure(string.rep("a", 16384)).bytes)
    equal("string-over", nil, Storage.measure(string.rep("a", 16385)))
    equal("key-over", nil, Storage.measure({[string.rep("k",129)] = true}))
end)

test("package-budget", function()
    local sizes = {other = 2000, kuku_second_A = 5000}
    local base = Storage.fit(sizes, "first", 10000)
    equal("reserved-both", true, base > 32000)
    sizes.other += 65536 - base
    equal("limit", 65536, Storage.fit(sizes, "first", 10000))
    sizes.other += 1
    equal("over", nil, Storage.fit(sizes, "first", 10000))
    sizes = {}
    for i = 1, 254 do sizes["k" .. i] = 1 end
    equal("keys", true, Storage.fit(sizes, "slot", 100) ~= nil)
    sizes.extra = 1
    equal("too-many-keys", nil, Storage.fit(sizes, "slot", 100))
end)

local function memoryStore()
    local store = {values = {}, writes = 0}
    function store.keys()
        local ids = {}
        for id in pairs(store.values) do table.insert(ids, id) end
        return ids
    end
    function store.get(id)
        if store.mode == "unreadable" then error("read") end
        if store.mode == "mismatch" and id == store.last then return {bad = true} end
        return store.values[id]
    end
    function store.set(id, value)
        store.writes += 1
        if store.mode == "throw" then error("write") end
        if store.mode == "refuse" then return false end
        if store.mode == "interrupt" then store.values[id] = "partial" error("interrupted") end
        store.last, store.values[id] = id, value
        return true
    end
    return store
end

test("banks", function()
    local store = memoryStore()
    local slots = Slots.new(store)
    equal("no-implicit", false, slots:open("world_1"))
    equal("no-writes", 0, store.writes)
    assert(slots:create("Same"))
    assert(slots:flush())
    local first = store.values.kuku_world_1_A
    equal("initial", 1, first.checkpointSeq)
    slots.world:advance(1, true)
    for _, mode in ipairs({"throw", "refuse", "interrupt", "mismatch"}) do
        store.mode = mode
        equal("failure", false, slots:flush())
        equal("no-advance", 1, slots.sequence)
        equal("dirty", true, slots:isDirty())
        equal("protected", true, first == store.values.kuku_world_1_A)
    end
    store.mode = nil
    assert(slots:flush())
    equal("accepted", 2, slots.sequence)
    equal("alternate", "B", slots.bank)
    local reopened = Slots.new(store)
    assert(reopened:open("world_1"))
    equal("newest", 2, reopened.sequence)
    equal("clock", 1000, reopened.world.state.clock.worldTimeMs)
    store.values.kuku_world_1_B = "partial"
    assert(reopened:open("world_1"))
    equal("fallback", "fallback", reopened.status)
    equal("older", 1, reopened.sequence)
    local conflict = table.clone(first)
    conflict.name = "other"
    store.values.kuku_world_1_B = conflict
    equal("tie", false, reopened:open("world_1"))
    equal("conflict", "conflicting-sequence", reopened.status)
    conflict.schemaVersion = 3
    equal("newer", false, reopened:open("world_1"))
    equal("unsupported", "newer-schema", reopened.status)
    store.mode = "unreadable"
    equal("read-failure", false, reopened:open("world_1"))
    equal("no-storage", false, Slots.new({}):create("Empty"))
    equal("lost-memory", false, Slots.new(memoryStore()):open("world_1"))
end)

test("slot-switch", function()
    local store = memoryStore()
    local s = Slots.new(store)
    assert(s:create("Same"))
    local old = s.world
    local callback = action(old, "save", {draft = HARBOR})
    old:advance(0.125, true)
    assert(save(old, HARBOR))
    equal("dirty-switch", false, s:create("Same"))
    assert(s:flush())
    s:suspend()
    old:advance(1, true)
    equal("held", 125, old.state.clock.worldTimeMs)
    equal("blocked", false, old:apply(callback))
    assert(s:create("Same"))
    equal("separate", "world_2", s.world.state.worldId)
    equal("no-records", nil, next(s.world.state.records))
    equal("fresh", 0, s.world.state.clock.worldTimeMs)
    s.world:advance(1, true)
    assert(s:flush())
    assert(s:open("world_1"))
    equal("name", "Same", s.name)
    equal("old-world", 125, s.world.state.clock.worldTimeMs)
    equal("old-rows", FACTION, s.world.state.records[FACTION].id)
    reject(s.world, callback, "wrong-session")
    equal("physical-block", true, s.world.physicalBlocked)
    equal("stale-clear", false, s.world:confirmTeardown(old.state.sessionId, true))
    equal("bare-flag-denied", false, s.world:confirmTeardown(s.world.state.sessionId, true))
    equal("old-still-blocked", false, old:apply(callback))
    assert(s:open("world_2"))
    equal("second", 1000, s.world.state.clock.worldTimeMs)
end)

test("migration-copy", function()
    local store = memoryStore()
    local s = Slots.new(store)
    assert(s:create("Old"))
    assert(s:flush())
    local legacy = store.values.kuku_world_1_A
    legacy.schemaVersion, legacy.pendingDecisions = 1, nil
    assert(s:open("world_1"))
    equal("migration", "migrated", s.status)
    equal("source", nil, legacy.pendingDecisions)
    equal("new-section", "table", type(s.world.state.pendingDecisions))
    store.mode = "interrupt"
    equal("interrupted", false, s:flush())
    equal("preserved", true, legacy == store.values.kuku_world_1_A)
    legacy.owners = {bad = "missing"}
    equal("missing", false, Slots.new(store):open("world_1"))
    equal("no-overwrite", 2, store.writes)
end)

test("admission", function()
    local store, slots = memoryStore(), nil
    store.values.extra = {string.rep("a", 16000),string.rep("a", 16000),string.rep("a", 16000),string.rep("a", 16000)}
    slots = Slots.new(store)
    assert(slots:create("Small"))
    assert(slots:flush())
    local d = mutable(HARBOR)
    d.description = string.rep("b", 2000)
    reject(slots.world, action(slots.world, "save", {draft = d}), "store-full")
    equal("no-write", 1, store.writes)
    for _ = 1, 32 do slots:tick() end
    equal("clean-idle", 1, store.writes)
    store.mode = "refuse"
    slots.world:advance(1, true)
    for _ = 1, 160 do slots:tick() end
    equal("bounded-retries", 4, store.writes)
    equal("still-dirty", true, slots:isDirty())
end)

test("claim-load", function()
    local store = memoryStore()
    store.values.kuku_harbor_A = sampleBank
    local s = Slots.new(store)
    assert(s:open("harbor"))
    equal("reserved", "patrol", s.claims.member_6)
    equal("same-six", 6, s.world.state.counters.member)
    equal("no-physical", 0, #s.world:placeResidents(Territories.new(3), COURTYARD.boundary.center, 1))
end)

test("slot-members", function()
    local store = memoryStore()
    local s = Slots.new(store)
    store.values.kuku_harbor_A = sampleBank
    assert(s:open("harbor"))
    equal("same-name", "Harbor", s.name)
    local previous = s.world
    local pending = order(previous, "release", newest)
    assert(s:create("Harbor"))
    equal("isolated-claims", nil, next(s.claims))
    equal("distinct", "world_1", s.world.state.worldId)
    equal("no-members", nil, s.world.state.counters.member)
    reject(s.world, pending, "wrong-session")
    assert(s:flush())
    assert(s:open("harbor"))
    equal("same-claims", "patrol", s.claims.member_5)
    equal("same-clock", 2, s.world.state.clock.worldTimeMs)
end)

test("coalesced", function()
    local store = memoryStore()
    local s = Slots.new(store)
    assert(s:create("Harbor"))
    for i = 1, 7 do
        s.world:advance(0.1, true)
        s:tick()
    end
    equal("held", 0, store.writes)
    s:tick()
    equal("one", 1, store.writes)
    for _ = 1, 120 do
        s.world:advance(0.01, true)
        s:tick()
    end
    equal("periodic", 2, store.writes)
    equal("time", 1900, store.values.kuku_world_1_B.clock.worldTimeMs)
end)

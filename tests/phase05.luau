local Storage = require("@/storage")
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

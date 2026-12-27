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

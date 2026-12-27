-- Park-Miller v1. All intermediate products are exact Luau integers.
local Sources = {}
local modulus = 2147483647
local function stream(state)
    return table.freeze({ version = 1, state = state })
end

function Sources.streams(seed)
    assert(type(seed) == "number" and seed % 1 == 0 and seed > 0 and seed < modulus, "invalid-seed")
    local result = {}
    for index, name in ipairs({"selection", "timing", "appearance", "conflict"}) do
        result[name] = stream((seed - 1 + (index - 1) * 104729) % (modulus - 1) + 1)
    end
    return table.freeze(result)
end

function Sources.draw(current)
    assert(current.version == 1, "unknown-generator")
    local state = (current.state * 16807) % modulus
    return stream(state), (state - 1) / (modulus - 1)
end

function Sources.allocate(counters, records, kind)
    local serial = counters[kind] or 0
    local id
    repeat
        if serial >= 2^53 - 1 then return nil end
        serial += 1
        id = kind .. "_" .. string.format("%.0f", serial)
    until not records[id]
    counters[kind] = serial
    return id
end

function Sources.advance(clock, seconds, playing)
    if playing ~= true or type(seconds) ~= "number" or not (seconds > 0 and seconds < math.huge) then
        return clock
    end
    local elapsed = seconds * 1000 + clock.carryMs
    local whole = math.floor(elapsed)
    if whole + clock.worldTimeMs >= 2^53 then return clock end
    return table.freeze({
        worldTimeMs = clock.worldTimeMs + whole,
        carryMs = elapsed - whole,
    })
end

return table.freeze(Sources)

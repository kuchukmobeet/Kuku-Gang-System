-- Only bounded plain data may cross from a menu into the world.
local Records = {}

function Records.id(value)
    return type(value) == "string" and #value <= 80 and string.match(value, "^[%w_-]+$") ~= nil
end

function Records.integer(value)
    return type(value) == "number" and value >= 0 and value < 2^53 and value % 1 == 0
end

function Records.capture(command)
    if type(command) ~= "table" or getmetatable(command) ~= nil then
        return nil, "invalid-command"
    end
    local remaining, bytes = 256, 16384
    local function copy(value, depth)
        remaining -= 1
        assert(remaining >= 0 and depth <= 10)
        if type(value) == "table" then
            assert(getmetatable(value) == nil)
            local result = {}
            for key, item in pairs(value) do
                assert((type(key) == "string" and #key <= 80) or Records.integer(key))
                if type(key) == "string" then bytes -= #key end
                -- Preserve only the opaque token held by the menu snapshot.
                if depth == 0 and key == "sessionId" then
                    assert(type(item) == "table" and table.isfrozen(item) and next(item) == nil)
                    result[key] = item
                else
                    result[key] = copy(item, depth + 1)
                end
                assert(bytes >= 0)
            end
            return table.freeze(result)
        end
        assert(type(value) == "boolean" or (type(value) == "string" and #value <= 4096)
            or (type(value) == "number" and math.abs(value) < math.huge))
        if type(value) == "string" then bytes -= #value end
        return value
    end
    local ok, captured = pcall(copy, command, 0)
    if not ok then return nil, "invalid-command" end
    return captured
end

function Records.list(items)
    if type(items) ~= "table" then return false end
    local count, largest = 0, 0
    for index in pairs(items) do
        if not Records.integer(index) or index < 1 then return false end
        count += 1
        largest = math.max(largest, index)
    end
    return count == largest
end

return table.freeze(Records)

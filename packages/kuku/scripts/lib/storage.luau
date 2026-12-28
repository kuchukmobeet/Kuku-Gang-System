-- Mirror the limits of the offline Luau storage bridge before calling it.
local Storage = {}

local function quoted(s, limit)
    if #s > limit then return nil, "string-limit" end
    if string.find(s, "\0", 1, true) then return nil, "nul-byte" end
    local bytes = #s + 2
    -- Use the longest JSON escape for control bytes.
    if #s > 128 then
        -- Plain byte searches avoid the VM's per-character pattern budget.
        for i = 1, 31 do
            if string.find(s, string.char(i), 1, true) then return #s * 6 + 2 end
        end
        if string.find(s, '"', 1, true) or string.find(s, '\\', 1, true) then return #s * 2 + 2 end
    elseif string.find(s, '[%c"\\]') then
        for c in string.gmatch(s, '[%c"\\]') do
            bytes += if c == '"' or c == '\\' then 1 else 5
        end
    end
    return bytes
end

-- Repeated record field names dominate validation on populated worlds.
local keyCosts, cached = {},0
local function keyCost(k)
    if keyCosts[k] then return keyCosts[k] end
    local size, issue = quoted(k,128)
    if size and cached < 512 then keyCosts[k]=size cached+=1 end
    return size,issue
end

function Storage.measure(root)
    local nodes, deepest = 0, 0
    local function visit(value, depth)
        if depth > 8 then return nil, "depth-limit" end
        if depth > deepest then deepest = depth end
        nodes += 1
        if nodes > 1024 then return nil, "node-limit" end
        local kind = type(value)
        if kind == "string" then return quoted(value, 16384) end
        if kind == "boolean" then return if value then 4 else 5 end
        if kind == "number" then
            if not (math.abs(value) < math.huge) then return nil, "invalid-number" end
            -- Different JSON formatters can represent a double differently.
            if value % 1 ~= 0 or math.abs(value) >= 2^53 then return 25 end
            return #tostring(value)
        end
        if kind ~= "table" or getmetatable(value) ~= nil then return nil, "unsupported-value" end
        local size, entries, largest, array = 2, 0, 0, nil
        for k, child in pairs(value) do
            if entries > 0 then size += 1 end
            entries += 1
            if type(k) == "string" then
                if array == true then return nil, "mixed-keys" end
                array = false
                local cost, issue = keyCost(k)
                if not cost then return nil, issue end
                size += cost + 1
            elseif type(k) == "number" and k >= 1 and k % 1 == 0 then
                if array == false then return nil, "mixed-keys" end
                array, largest = true, math.max(largest, k)
            else return nil, "invalid-key" end
            local cost, issue = visit(child, depth + 1)
            if not cost then return nil, issue end
            size += cost
        end
        if array and largest ~= entries then return nil, "sparse-array" end
        return size
    end
    local bytes, issue = visit(root, 0)
    if not bytes then return nil, issue end
    return {bytes = bytes, nodes = nodes, depth = deepest}
end

function Storage.same(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for key, value in pairs(a) do
        if not Storage.same(value, b[key]) then return false end
    end
    for key in pairs(b) do
        if a[key] == nil then return false end
    end
    return true
end

function Storage.key(id, bank)
    return "kuku_" .. id .. "_" .. bank
end

-- Account for each stored value separately, including keys unrelated to Kuku slots.
function Storage.scan(api)
    if not api or not api.keys or not api.get or not api.set then return nil, "storage-unavailable" end
    local ok, keys = pcall(api.keys)
    if not ok or type(keys) ~= "table" then return nil, "store-unreadable" end
    local sizes = {}
    for _, key in ipairs(keys) do
        if type(key) ~= "string" then return nil, "invalid-key" end
        local success, value = pcall(api.get, key)
        if not success or value == nil then return nil, "store-unreadable" end
        local size, reason = Storage.measure(value)
        if not size then return nil, reason end
        sizes[key] = size.bytes
    end
    return sizes
end

function Storage.fit(sizes, id, bytes)
    -- Reserve room for the other bank of every slot even on its first write.
    local costs, pairsById = {}, {}
    for key, n in pairs(sizes) do
        local slot = key:match("^kuku_([%w_-]+)_[AB]$")
        if slot then pairsById[slot] = math.max(pairsById[slot] or 0, n)
        else costs[key] = n end
    end
    pairsById[id] = math.max(pairsById[id] or 0, bytes)
    for slot, n in pairs(pairsById) do
        costs[Storage.key(slot, "A")] = n
        costs[Storage.key(slot, "B")] = n
    end
    local total, count = 2, 0
    for key, n in pairs(costs) do
        local keySize = quoted(key, 128)
        if not keySize then return nil, "key-limit" end
        if count > 0 then total += 1 end
        count += 1
        total += keySize + 1 + n
    end
    if count > 256 then return nil, "key-count" end
    if total > 65536 then return nil, "store-full" end
    return total
end

return table.freeze(Storage)

local pass = 0
local function accepts(key, value)
    local ok, result = pcall(vise.storage.set, key, value)
    return ok and result == true
end

vise.on_tick(function()
    pass += 1
    if pass == 1 then
        local v = 0
        for _ = 1, 8 do v = {v} end
        assert(accepts("limit", v) and not accepts("limit", {v}))
        assert(accepts("limit", table.create(1023, 1)) and not accepts("limit", table.create(1024, 1)))
        assert(accepts("limit", string.rep("x", 16384)) and not accepts("limit", string.rep("x", 16385)))
    elseif pass == 2 then
        local text = string.rep("a", 16384)
        assert(accepts("limit", {text, text, text, string.rep("a", 16384 - 23)}))
        assert(not accepts("limit", {text, text, text, string.rep("a", 16384 - 22)}))
        vise.log("LIMITS verified")
    end
end)

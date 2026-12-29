-- This VM actually calls the native. Dispatch is permitted only synchronously
-- inside its one attempt to open an already prepared supervisor reservation.
local rpc=vise.exports
local asking,attempted,id,beat=false,false,nil,0
local function log(s) vise.log("[KukuIssuer] "..s) end
rpc.provide(channel.."pulse",function() return id or 0,beat end)
rpc.provide(channel.."issue",function(hash,x,y,z,heading)
    if not asking or attempted or hash~="0xFD8BE3600D59CC8B" then return 0 end
    attempted=true
    id=vise.native.call("VISE::_CREATE_PED_TRACKED","u64,v3,f32->u32",hash,x,y,z,heading)
    return id
end)
local function request()
    if attempted or asking or not rpc.has(channel.."start") then return end
    asking=true
    local ok,held=pcall(rpc.call,channel.."start",mode)
    asking=false
    if not ok then
        attempted=true
        log("dispatch error "..tostring(held))
    elseif held then
        log("registered id="..tostring(id).." beat="..beat)
        if mode=="stopped" then error("Kuku deliberate owner tick failure after registration") end
    end
end
vise.on_tick(function()
    beat+=1
    -- At 30 Hz two 250 ms watcher scans take about 16 ticks. This is only a
    -- timing aid. The supervisor must still observe state 1 *after* replacement.
    if mode=="timed" and beat<14 then return end
    if mode~="pending" then request() end
end)
vise.on_unload(function(reason)
    -- Fault injection only. Place submission exactly at the replacement boundary
    -- so the short asynchronous window does not depend on watcher latency.
    if reason=="reload" and mode=="pending" and beat>0 then request() end
    log("unload="..tostring(reason).." id="..tostring(id).." beat="..beat)
end)
log("loaded "..mode)

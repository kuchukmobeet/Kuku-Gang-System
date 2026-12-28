-- Read-only comparison. A silent tick stream cannot report a pause transition.
local last,count=nil,0
local function flag(name)
    local ok,value=pcall(vise.native.call,name,"->b")
    return if ok and type(value)=="boolean" then tostring(value) else "unknown"
end
vise.on_tick(function()
    if count>=7200 or not vise.native.available() then return end
    count+=1
    local now="clockPaused="..flag("CLOCK::_IS_CLOCK_PAUSED").." pauseFlag="..flag("MISC::_GET_PAUSE_STATE_FLAGS")
    if last~=now or count%150==0 then
        local ok,ms=pcall(vise.native.call,"MISC::GET_GAME_TIMER","->i32")
        vise.log("[KukuPause v2] tick="..count.." timer="..(if ok then tostring(ms) else "unknown").." "..now)
        last=now
    end
end)

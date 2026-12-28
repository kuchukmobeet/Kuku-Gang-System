-- Observe a manual play / pause / resume cycle. Never change the clock.
local last,count=nil,0
vise.on_tick(function()
    if count>=3600 or not vise.native.available() then return end
    count+=1
    local ok,value=pcall(vise.native.call,"CLOCK::_IS_CLOCK_PAUSED","->b")
    local now=if ok and type(value)=="boolean" then tostring(value) else "unknown"
    if last~=now or count%300==0 then
        vise.log("[KukuPause v1] tick="..count.." clockPaused="..now)
        last=now
    end
end)

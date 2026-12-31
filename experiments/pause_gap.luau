-- Read-only pause experiment. Compare the frame callback delta and game timer
-- against an independent observation of the visible pause menu.
local previous,frame,flags,tick=nil,nil,nil,0
local function log(s) vise.log("[KukuGap1] "..s) end
vise.on_tick(function(dt)
    if tick>=6000 or not vise.native.available() then return end
    tick+=1
    local call=vise.native.call
    local ms=call("MISC::GET_GAME_TIMER","->i32")
    local f=call("MISC::GET_FRAME_COUNT","->i32")
    local status=tostring(call("CLOCK::_IS_CLOCK_PAUSED","->b")).."/"..tostring(call("MISC::_GET_PAUSE_STATE_FLAGS","->b"))
    if tick%60==0 or flags~=status or dt>0.2 or (previous and (ms<=previous or ms-previous>200))
        or (frame and f-frame~=1) then
        if tick<=5 or not previous or flags~=status or tick%60==0 or dt>0.2 or ms-previous>200 or f-frame>5 then
            log(string.format("tick=%d dt=%.4f ms=%d gameStep=%d frameStep=%d flags=%s",
                tick,dt,ms,ms-(previous or ms),f-(frame or f),status))
        end
    end
    previous,frame,flags=ms,f,status
end)
vise.on_unload(function() log("end "..tick) end)

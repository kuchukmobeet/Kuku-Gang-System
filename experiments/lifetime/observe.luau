-- Bundle after generation.luau with the test runner. Never mutate the player.
local read=Generation.new(vise.events)
local count,first,player=0,nil,nil
vise.on_tick(function()
    if count>=60 or not vise.native.available() then return end
    local h=vise.native.call("PLAYER::PLAYER_PED_ID","->h")
    if not vise.native.handle_valid(h) then return end
    local id,reason=read(h)
    if not id or (first and (id~=first or h~=player)) then
        vise.log("[KukuLife] stopped "..tostring(reason or "changed").." after "..count)
        count=60
        return
    end
    first,player=id,h
    count+=1
    if count==1 or count==60 then vise.log("[KukuLife] player sample "..count.." token="..id) end
end)

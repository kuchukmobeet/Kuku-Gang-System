-- Read-only 09.02. No input, collision requests, task changes or entity creation.
local api = vise.native
local tick, done, prior, lastFlags = 0, false, {}, nil
local function log(s) vise.log("[KukuWalk4] "..s) end
local function read(name, sig, ...)
    local ok, a, b, c = pcall(api.call, name, sig, ...)
    if ok then return a, b, c end
    return nil
end
local function valid(h)
    return type(h)=="string" and #h==16 and api.handle_valid(h)
        and read("ENTITY::DOES_ENTITY_EXIST","h->b",h)==true
end
local function coords(h)
    local x,y,z=read("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)
    if type(x)=="number" and type(y)=="number" and type(z)=="number"
        and math.abs(x)<32760 and math.abs(y)<32760 and math.abs(z)<2600 and (x~=0 or y~=0) then
        return {x,y,z}
    end
end
local function ground(p,offset)
    local height=buffer.create(4)
    local hit=read("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD","v3,buf,buf->b",
        p[1],p[2],p[3]+offset,height,buffer.create(16))
    if hit==false then return "fallback",p[3] end
    if hit==true then
        local z=buffer.readf32(height,0)
        if math.abs(z)<2600 then return "exact",z end
    end
    return "unknown",nil
end
local function sample(p)
    local x,y,z=p[1],p[2],p[3]
    local kind,height=ground(p,2)
    local nav=read("PATH::IS_NAVMESH_LOADED_IN_AREA","v3,v3->b",x-2,y-2,z-3,x+2,y+2,z+3)
    local text=string.format("%.3f,%.3f,%.3f %s=%s nav=%s",x,y,z,kind,
        if height then string.format("%.3f",height) else "nil",tostring(nav))
    return text, kind=="exact" and nav==true and math.abs(z-height)<1.7
end
local function distance(a,b)
    return math.sqrt((a[1]-b[1])^2+(a[2]-b[2])^2)
end
local function scan(player,origin,ms)
    local count=read("VISE::_POOL_SNAPSHOT","i32->i32",0)
    if type(count)~="number" then done=true log("no snapshot") return end
    local found,used,feet,walks={},0,0,0
    local start=math.floor(tick/30)*24 % math.max(count,1)
    local candidates={}
    for h in pairs(prior) do table.insert(candidates,h) end
    for n=0,math.min(count,24)-1 do
        local i=(start+n)%count
        local h=read("VISE::_POOL_SNAPSHOT_AT","i32,i32->h",0,i)
        if h and not prior[h] then table.insert(candidates,h) end
    end
    for _,h in ipairs(candidates) do
        if h==player or not valid(h) or read("PED::IS_PED_A_PLAYER","h->b",h)~=false
            or read("PED::IS_PED_ON_FOOT","h->b",h)~=true then continue end
        if read("PED::IS_PED_HUMAN","h->b",h)~=true then continue end
        feet+=1
        local speed=read("ENTITY::GET_ENTITY_SPEED","h->f32",h)
        if type(speed)~="number" or not (speed>=0.55 and speed<2.8)
            or read("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",h,false,false,false)~=false then continue end
        walks+=1
        if read("ENTITY::IS_ENTITY_IN_AIR","h->b",h)~=false
            or read("ENTITY::IS_ENTITY_DEAD","h->b",h)~=false then continue end
        local p=coords(h)
        if not p or distance(p,origin)>240 then continue end
        local text,ready=sample(p)
        text..=string.format(" speed=%.3f walking=%s",speed,tostring(read("TASK::IS_PED_WALKING","h->b",h)))
        used+=1
        if not prior[h] and tick%60==0 then log("candidate "..text) end
        if ready then
            local before=prior[h]
            if before then
                local dt,dist=ms-before.ms,distance(p,before.p)
                if dt>=300 and dt<=2500 and dist>=0.65 and dist<=3*dt/1000 and math.abs(p[3]-before.p[3])<0.5 then
                    log("walk A "..before.text)
                    log("walk B "..text)
                    log(string.format("observed %.3fm in %dms",dist,dt))
                    done=true
                    return
                end
            end
            found[h]=if before and ms-before.ms<2000 then before else {p=p,ms=ms,text=text}
        end
        if used==4 then break end
    end
    prior=found
    if tick==1 or tick%120==0 then
        log("peds="..count.." start="..start.." foot="..feet.." walking="..walks.." sampled="..used)
    end
end
vise.on_tick(function()
    if tick>=1800 or not api.available() then return end
    tick+=1
    local clock=read("CLOCK::_IS_CLOCK_PAUSED","->b")
    local pause=read("MISC::_GET_PAUSE_STATE_FLAGS","->b")
    local flags=tostring(clock).."/"..tostring(pause)
    local changed=flags~=lastFlags
    if not changed and tick%15~=0 then return end
    local ms=read("MISC::GET_GAME_TIMER","->i32")
    if changed or tick%300==0 then log("tick="..tick.." timer="..tostring(ms).." flags="..flags) end
    lastFlags=flags
    if clock~=false or pause~=false or type(ms)~="number" then prior={} return end
    local h=read("PLAYER::PLAYER_PED_ID","->h")
    if not valid(h) or read("PED::IS_PED_A_PLAYER","h->b",h)~=true then prior={} return end
    local pos=coords(h)
    if not pos then return end
    if tick==1 then
        log("player "..sample(pos))
        -- Negative control beneath the same point. Never submit it for placement.
        local kind,height=ground(pos,-100)
        log(string.format("probeZ=%.3f %s=%s",pos[3]-100,kind,tostring(height)))
    end
    if not done then scan(h,pos,ms) end
end)
vise.on_unload(function() log("end ticks="..tick) end)
log("registered")

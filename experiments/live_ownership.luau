-- Single-use story-mode diagnostic for VISE 1.2.0. Never shipped in Kuku.
-- Leave disarmed on disk. Arm only a temporary copy in a verified game session.
local armed = false
if not armed then vise.log("[KukuOwner] disarmed") return end

local api=vise.native
local call=api.call
local model="0xFD8BE3600D59CC8B"
local create="VISE::_CREATE_PED_TRACKED"
local result="VISE::_CREATE_RESULT"
local release="VISE::_CREATE_RELEASE"
local log=function(s) vise.log("[KukuOwner] "..s) end
local function valid(h)
    return type(h)=="string" and #h==16 and h~=string.rep("\0",16) and api.handle_valid(h)==true
end
local function exists(h) return call("ENTITY::DOES_ENTITY_EXIST","h->b",h) end
local function player()
    local p=call("PLAYER::PLAYER_PED_ID","->h")
    if valid(p) and exists(p)==true and call("PED::IS_PED_A_PLAYER","h->b",p)==true then return p end
end
local function foot(h)
    return call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",h,false,false,false)==false
        and call("ENTITY::IS_ENTITY_DEAD","h->b",h)==false
end
local function coords(h) return call("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true) end
local function site(p)
    if not p or not foot(p) or call("CLOCK::_IS_CLOCK_PAUSED","->b")~=false then return nil end
    local x,y,z=coords(p)
    if not (math.abs(x)<32760 and math.abs(y)<32760 and math.abs(z)<2600) or (x==0 and y==0) then return nil end
    local heading=call("ENTITY::GET_ENTITY_HEADING","h->f32",p)
    for _,offset in ipairs({0,1.57,-1.57,3.14}) do
        local angle=heading+offset
        local a,b=x-math.sin(angle)*3.5,y+math.cos(angle)*3.5
        local ground,normal=buffer.create(4),buffer.create(16)
        if call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD","v3,buf,buf->b",a,b,z+2,ground,normal)~=true then continue end
        local c=buffer.readf32(ground,0)
        if not (math.abs(z-c)<1.7) then continue end
        if call("PATH::IS_NAVMESH_LOADED_IN_AREA","v3,v3->b",a-2,b-2,c-2,a+2,b+2,c+2)~=true then continue end
        if call("PATH::IS_POINT_ON_ROAD","v3->b",a,b,c)~=false then continue end
        if call("PED::GET_CLOSEST_PED","v3,f32,b,b,buf,b,b,b,b->b",a,b,c,2.5,true,true,buffer.create(16),true,true,true,true)~=false then continue end
        return {a,b,c+0.35,heading}
    end
end

local state,age,stream,request,subject,origin="check",0,false,nil,nil,nil
local deleted,absent,timedOut=false,0,false
local function unstream()
    if stream then
        stream=false
        local ok=pcall(call,"STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED","u64->",model)
        log("model release call="..tostring(ok))
    end
end
local function stop(reason)
    state="done"
    unstream()
    log(reason.." requestHeld="..tostring(request~=nil).." deleteIssued="..tostring(deleted))
end
local function drop()
    local ok,value=pcall(call,release,"u32->b",request)
    if ok and value==true then request=nil log("request released=true") return true end
    log("request release unconfirmed")
    return false
end
local function same(h)
    local status,again=call(result,"u32->i32,h",request)
    return status==2 and again==h
end
local function verify(h)
    if not valid(h) or not same(h) then return false,"invalid or changed result" end
    local p=player()
    if not p or p~=origin or h==p then return false,"player changed or equal" end
    if exists(h)~=true then return false,"missing ped" end
    local ped=call("ENTITY::IS_ENTITY_A_PED","h->b",h)
    if ped~=true then return false,"unexpected entity type" end
    local isPlayer=call("PED::IS_PED_A_PLAYER","h->b",h)
    local hash=call("ENTITY::GET_ENTITY_MODEL","h->u64",h)
    local owner=call("ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT","h->b",h)
    log(string.format("state=2 bytes=%d sameResult=true exists=true ped=%s player=%s model=%s owner=%s",
        #h,tostring(ped),tostring(isPlayer),tostring(hash),tostring(owner)))
    if isPlayer~=false or hash~=model or owner~=true or not foot(h) then
        return false,"ownership or body check failed"
    end
    return true
end
local function tick(dt)
    age+=math.clamp(dt,0,0.5)
    if state=="check" then
        if not api.available() or api.resolve(create)~="0x5649534554525031"
            or api.resolve(result)~="0x5649534554525231" or api.resolve(release)~="0x5649534554525831"
            or not api.resolve("PED::DELETE_PED") then return stop("unavailable") end
        origin=player()
        if not site(origin) then return stop("no safe candidate") end
        if call("STREAMING::IS_MODEL_VALID","u64->b",model)~=true then return stop("invalid model") end
        if call("STREAMING::IS_MODEL_A_PED","u64->b",model)~=true then return stop("unverified ped model") end
        call("STREAMING::REQUEST_MODEL","u64->",model)
        stream,state,age=true,"loading",0
    elseif state=="loading" then
        if age>10 then return stop("model timeout") end
        if call("STREAMING::HAS_MODEL_LOADED","u64->b",model)~=true then return end
        if player()~=origin then return stop("player changed") end
        local pos=site(origin)
        if not pos then return stop("candidate unavailable") end
        state="submitting"
        local id=call(create,"u64,v3,f32->u32",model,pos[1],pos[2],pos[3],pos[4])
        if type(id)~="number" or id<1 or id%1~=0 or id>4294967295 then return stop("uncertain dispatch") end
        request,state,age=id,"pending",0
        log(string.format("submitted id=%d target=%.2f,%.2f,%.2f",id,pos[1],pos[2],pos[3]))
    elseif state=="pending" then
        if age>10 and not timedOut then timedOut=true log("timeout, draining with writes disabled") end
        local code,h=call(result,"u32->i32,h",request)
        if code==1 then return end
        if code==3 then drop() return stop("creation failed") end
        if code~=2 then return stop("unknown request") end
        subject=h
        local proven,reason=verify(subject)
        if not proven or timedOut then
            drop()
            return stop(reason or "late result, quarantined")
        end
        -- Only the current tick's exact, positively owned, non-player result.
        -- Do not claim a mission entity or select a replacement for cleanup.
        local handle=buffer.create(16)
        buffer.writestring(handle,0,subject,16)
        if not same(subject) or player()~=origin or exists(subject)~=true
            or call("ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT","h->b",subject)~=true then
            drop()
            return stop("lost identity")
        end
        deleted=true
        call("PED::DELETE_PED","buf->",handle)
        drop()
        unstream()
        state,age="retiring",0
    elseif state=="retiring" then
        if exists(subject)==false and player()==origin then absent+=1 else absent=0 end
        if absent>=5 then return stop("confirmed absent 5 consecutive ticks") end
        if age>=5 then stop("retirement unconfirmed") end
    end
end
vise.on_tick(function(dt)
    if state=="done" then return end
    local ok,err=pcall(tick,dt)
    if not ok then
        if state=="pending" and request and not deleted and not subject then
            if not timedOut then log("poll interrupted, draining without writes") end
            timedOut=true
        else
            if request and subject then drop() end
            stop("error in "..state.." "..tostring(err))
        end
    end
end)
vise.on_unload(function(reason)
    if reason~="shutdown" then unstream() end
    if request then log("unresolved at unload") end
end)
log("armed for one request")

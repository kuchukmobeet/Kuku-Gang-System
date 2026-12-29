-- Single-use story-mode diagnostic for VISE 1.2.0. Never shipped in Kuku.
-- Leave disarmed on disk. Arm only a temporary copy in a verified game session.
local armed = false
local pair = false
local lifetime = nil -- injected only in the disposable generation test bundle
local publish = false -- single-subject read-only observer reload test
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
local function site(p,other)
    if not p or not foot(p) or call("CLOCK::_IS_CLOCK_PAUSED","->b")~=false then return nil end
    local x,y,z=coords(p)
    if not (math.abs(x)<32760 and math.abs(y)<32760 and math.abs(z)<2600) or (x==0 and y==0) then return nil end
    local heading=call("ENTITY::GET_ENTITY_HEADING","h->f32",p)
    for _,offset in ipairs({0,1.57,-1.57,3.14}) do
        local angle=heading+offset
        local a,b=x-math.sin(angle)*3.5,y+math.cos(angle)*3.5
        if other and (a-other[1])^2+(b-other[2])^2<16 then continue end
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

local state,age,stream,origin="check",0,false,nil
local jobs,seen={},{}
local absentTicks=0
local timedOut,blocked=false,false
local playerToken,round,samples=nil,1,0
local retired,slots={},{}
local reused=false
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
    local held,deletes=0,0
    for _,job in ipairs(jobs) do
        if not job.released then held+=1 end
        if job.deleted then deletes+=1 end
    end
    log(reason.." submitted="..#jobs.." held="..held.." deletes="..deletes)
end
local function drop(job)
    if job.attempted then return end
    job.attempted=true
    local ok,value=pcall(call,release,"u32->b",job.id)
    job.released=ok and value==true
    log("id="..job.id.." request released="..tostring(job.released))
end
local function same(job)
    local status,again=call(result,"u32->i32,h",job.id)
    return status==2 and again==job.h
end
local function verify(job,afterRelease)
    local h=job.h
    if not valid(h) or (not afterRelease and not same(job)) then return false,"invalid or changed result" end
    local p=player()
    if not p or p~=origin or h==p then return false,"player changed or equal" end
    if exists(h)~=true then return false,"missing ped" end
    local ped=call("ENTITY::IS_ENTITY_A_PED","h->b",h)
    if ped~=true then return false,"unexpected entity type" end
    local isPlayer=call("PED::IS_PED_A_PLAYER","h->b",h)
    local hash=call("ENTITY::GET_ENTITY_MODEL","h->u64",h)
    local owner=call("ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT","h->b",h)
    if not afterRelease then
        log(string.format("state=2 bytes=%d sameResult=true exists=true ped=%s player=%s model=%s owner=%s",
            #h,tostring(ped),tostring(isPlayer),tostring(hash),tostring(owner)))
    end
    if isPlayer~=false or hash~=model or owner~=true or not foot(h) then
        return false,"ownership or body check failed"
    end
    if lifetime then
        if lifetime(p)~=playerToken then return false,"player lifetime changed" end
        local token=lifetime(h)
        if not token or token==playerToken then return false,"unproven lifetime" end
        if afterRelease then
            if not job.released or token~=job.token then return false,"lifetime changed" end
        else
            local slot=token:sub(1,4)
            local prior=slots[slot]
            if prior then
                if prior.round==round or prior.token==token then return false,"slot collision" end
                reused=true
                log("slot reuse old="..prior.token.." new="..token)
            end
            job.token,job.round=token,round
            slots[slot]=job
            log("round="..round.." id="..job.id.." token="..token)
        end
    end
    if pair and not afterRelease then
        local x,y,z=coords(h)
        local pos=job.pos
        local d=(x-pos[1])^2+(y-pos[2])^2
        log(string.format("id=%d horizontalError=%.3f deltaZ=%.3f",job.id,math.sqrt(d),z-pos[3]))
        if not (d<=2.25 and math.abs(z-pos[3])<=2) then return false,"placement mismatch" end
    end
    return true
end

local function poll(job)
    local code,h=call(result,"u32->i32,h",job.id)
    if code==1 then return end
    job.terminal=true
    if code~=2 and code~=3 then blocked=true log("unknown request") return end
    job.canRelease=true
    if code==3 then log("creation failed") return end
    if not valid(h) or seen[h] then blocked=true log("invalid or duplicate handle") return end
    seen[h]=true
    job.h=h
    local proven,reason=verify(job)
    if not proven then blocked=true log(reason) return end
    job.ready=true
end

local function retire(job)
    local h=job.h
    local handle=buffer.create(16)
    buffer.writestring(handle,0,h,16)
    if lifetime then
        local ok,why=verify(job,true)
        if not ok then blocked=true log(why) return end
    elseif not same(job) or player()~=origin or exists(h)~=true
        or call("ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT","h->b",h)~=true then
        blocked=true
        log("lost identity")
        return
    end
    job.deleted=true
    call("PED::DELETE_PED","buf->",handle)
end

local function tick(dt)
    age+=math.clamp(dt,0,0.5)
    if state=="check" then
        if not api.available() or api.resolve(create)~="0x5649534554525031"
            or api.resolve(result)~="0x5649534554525231" or api.resolve(release)~="0x5649534554525831"
            or not api.resolve("PED::DELETE_PED") then return stop("unavailable") end
        local p=player()
        if not site(p) then return stop("no safe candidate") end
        if lifetime then
            local token=lifetime(p)
            if not token or (origin and (p~=origin or token~=playerToken)) then return stop("no stable player") end
            playerToken=token
        end
        origin=p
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
        local sites={pos}
        if pair then
            sites[2]=site(origin,pos)
            if not sites[2] then return stop("second site unavailable") end
        end
        state="submitting"
        for _,target in ipairs(sites) do
            local ok,id=pcall(call,create,"u64,v3,f32->u32",model,target[1],target[2],target[3],target[4])
            if not ok or type(id)~="number" or not (id>=1 and id%1==0 and id<=4294967295) then
                blocked=true
                log("uncertain dispatch")
                break
            end
            if jobs[1] and id==jobs[1].id then return stop("duplicate request id, quarantined") end
            table.insert(jobs,{id=id,pos=target})
            log(string.format("submitted id=%d target=%.2f,%.2f,%.2f",id,target[1],target[2],target[3]))
        end
        if #jobs==0 then return stop("no known request") end
        state,age="pending",0
    elseif state=="pending" then
        if age>10 and not timedOut then timedOut=true log("timeout, draining with writes disabled") end
        -- Poll in reverse order. Check all new results for collisions before any write.
        local waiting=false
        for i=#jobs,1,-1 do
            local job=jobs[i]
            if not job.terminal then
                local ok,err=pcall(poll,job)
                if not ok then
                    if not blocked then log("poll interrupted "..tostring(err)) end
                    blocked=true
                end
                if not job.terminal then waiting=true end
            end
        end
        for _,job in ipairs(jobs) do
            if job.canRelease and not job.attempted then
                if not lifetime and job.ready and not blocked and not timedOut then
                    -- The only permitted write is on the exact result in its first ready tick.
                    local ok,err=pcall(retire,job)
                    if not ok then blocked=true log("cleanup error "..tostring(err)) end
                end
                drop(job)
                if not job.released then blocked=true end
            end
        end
        if waiting then return end
        unstream()
        for _,job in ipairs(jobs) do
            if blocked or timedOut or not job.ready or not job.released or (not lifetime and not job.deleted) then
                return stop("incomplete, quarantined")
            end
        end
        state,age=if lifetime then "observing" else "retiring",0
    elseif state=="observing" then
        for _,old in ipairs(retired) do
            local current,why=lifetime(old.h)
            if current or why~="missing" or exists(old.h)~=false then return stop("retired identity not absent") end
        end
        for _,job in ipairs(jobs) do
            local ok,why=verify(job,true)
            if not ok then return stop(why) end
        end
        samples+=1
        if publish and samples%15==1 then
            local job=jobs[1]
            local bytes=""
            for i=1,16 do bytes..=string.format("%02X",string.byte(job.h,i)) end
            -- A hint for an independent reader. No control messages are accepted.
            pcall(vise.events.emit,"kuku.lifetime.v1.sample",bytes..":"..job.token)
        end
        if samples<(if publish then 360 else 90) then return end
        log("round="..round.." stableTicks="..samples.." retiredRejected="..#retired)
        for _,job in ipairs(jobs) do
            retire(job)
            if blocked then return stop("retirement blocked") end
        end
        state,age="retiring",0
    elseif state=="retiring" then
        local absent=player()==origin
        for _,job in ipairs(jobs) do
            if exists(job.h)~=false then absent=false end
            if lifetime then
                local current,why=lifetime(job.h)
                if current or why~="missing" then absent=false end
            end
        end
        absentTicks=if absent then absentTicks+1 else 0
        if absentTicks>=5 then
            if lifetime then
                for _,job in ipairs(jobs) do table.insert(retired,job) end
                log("retired="..#retired.." absentTicks=5 reused="..tostring(reused))
                if not publish and not reused and round<3 then
                    jobs,round,samples,absentTicks={},round+1,0,0
                    state,age="check",0
                    return
                end
            end
            return stop("confirmed absent 5 consecutive ticks")
        end
        if age>=5 then stop("retirement unconfirmed") end
    end
end
vise.on_tick(function(dt)
    if state=="done" then return end
    local ok,err=pcall(tick,dt)
    if not ok then stop("error in "..state.." "..tostring(err)) end
end)
vise.on_unload(function(reason)
    if reason~="shutdown" then unstream() end
    for _,job in ipairs(jobs) do
        if not job.released then log("unresolved at unload id="..job.id) end
    end
end)
log(if lifetime then "generation check, three rounds maximum" elseif pair then "armed for one same-model pair" else "armed for one request")

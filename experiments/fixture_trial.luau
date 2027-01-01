-- Disposable 09.14 story-mode experiment. Only the tracked NPC receives tasks.
-- The point is ours (in metres relative to one measured bin), not an engine GUID.
local trial={}
local api=vise.native
local call=api.call
local check=libs.generation.preflight(vise.events)
local lifetime=libs.generation.object(vise.events)
local function log(s) vise.log("[KukuBin] "..s) end
local function frame() return call("MISC::GET_FRAME_COUNT","->i32") end
local function coords(h) return call("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true) end
local function heading(h) return call("ENTITY::GET_ENTITY_HEADING","h->f32",h) end
local function valid(h)
    return type(h)=="string" and #h==16 and h~=string.rep("\0",16)
        and api.handle_valid(h)==true and call("ENTITY::DOES_ENTITY_EXIST","h->b",h)==true
end
local function distance(x,y,pos) return math.sqrt((x-pos[1])^2+(y-pos[2])^2) end
local function front(x,y,z,h,r)
    return {x-math.sin(h)*r,y+math.cos(h)*r,z+.019}
end
local hash="0xD4CD0B6F41C4BED4"
local lean,watch=0xE947F606,0xAD5C9085
local bx,by,bz,bh=-5343.712,3505.884,65.816,3.659
local bin={id="motel_bin",kind="existing",expectedType="bin",position={bx,by,bz},
    fixture={model=hash:lower(),headingRadians=bh,scenario="lean_railing_front"}}
local slot={id="front",position=front(bx,by,bz,bh,.68),approach={-5342.474,3503.712,65.790},headingRadians=bh-math.pi}
local spot={id="rest",type="lean",objectId=bin.id,position=slot.position,
    capacity=1,slots={slot},fallback="solo",durationSeconds={1,1},weight=1}
local seats=libs.activities.new({id="motel",objects={bin},activitySpots={spot}})
local object,identity,token,actor
local phase,started,last,first,contacts,maxHeightError="prepare",0,nil,nil,0,0

-- One short object-only segment through the known lid. No retries
-- against neighbouring props. Never adopt a replacement, even of the same model.
local function trace(p)
    local id=call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE",
        "v3,v3,i32,h,i32->i32",bx,by,67.55,bx,by,66.30,16,p,4)
    if type(id)~="number" or id<=0 then return nil end
    local hit,pos,out=buffer.create(16),buffer.create(32),buffer.create(32)
    if call("SHAPETEST::GET_SHAPE_TEST_RESULT","i32,buf,buf,buf,buf,i32->i32",
        id,hit,pos,buffer.create(32),out,0)~=2 or buffer.readi32(hit,0)==0
        or math.abs(buffer.readf32(pos,0)-bx)>.02
        or math.abs(buffer.readf32(pos,4)-by)>.02
        or math.abs(buffer.readf32(pos,8)-66.868)>.02 then return nil end
    return buffer.readstring(out,0,16)
end
local function inspect(p)
    local h=if p then trace(p) else object
    if (object and h~=object) or not valid(h) or call("ENTITY::IS_ENTITY_AN_OBJECT","h->b",h)~=true then return end
    local key=lifetime(h)
    if not key or (identity and identity~=key) or call("ENTITY::GET_ENTITY_MODEL","h->u64",h)~=hash then return end
    local x,y,z=coords(h)
    local angle=heading(h)
    if not libs.geometry.point({x,y,z}) or not libs.geometry.heading(angle)
        or distance(x,y,bin.position)>.02 or math.abs(z-bz)>.02
        or math.cos(angle-bh)<math.cos(.02) or lifetime(h)~=key then return end
    object,identity=h,key
    return {x,y,z},angle,front(x,y,z,angle,.68)
end
local function occupant(pos,range)
    local out=buffer.create(32)
    local found=call("PED::GET_CLOSEST_PED","v3,f32,b,b,buf,b,b,b,b->b",
        pos[1],pos[2],pos[3]+.85,range,true,true,out,true,true,true,true)
    if found==false then return false end
    if found==true then return buffer.readstring(out,0,16) end
    return nil
end
local function ground(pos)
    local a,b,c=table.unpack(pos)
    local z,normal=buffer.create(4),buffer.create(16)
    return call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD","v3,buf,buf->b",a,b,c+1.6,z,normal)==true
        and math.abs(buffer.readf32(z,0)-c)<.05 and buffer.readf32(normal,8)>.98
        and call("PATH::IS_NAVMESH_LOADED_IN_AREA","v3,v3->b",a-2,b-2,c-2,a+2,b+2,c+2)==true
        and call("PATH::IS_POINT_ON_ROAD","v3->b",a,b,c)==false
end
function trial.ready()
    return check() and type(vise.joaat)=="function"
end
local function nearby(p)
    local x,y,z=coords(p)
    return distance(x,y,bin.position)<32 and distance(x,y,bin.position)>5 and math.abs(z-bz)<3
        and call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",p,false,false,false)==false
        and call("ENTITY::IS_ENTITY_DEAD","h->b",p)==false and call("CLOCK::_IS_CLOCK_PAUSED","->b")==false
end
function trial.site(p)
    if not nearby(p) or not inspect(p) then log("unverified fixture") return end
    local a=slot.approach
    if not ground(a) or not ground(slot.position) or occupant(slot.position,1.2)~=false
        or occupant(a,2.5)~=false then log("blocked approach") return end
    log("free "..identity.." "..hash)
    return {a[1],a[2],a[3]+.35,slot.headingRadians}
end
local function observe(owner,j,n,p)
    local pos,angle,point=inspect(p)
    if not pos then return nil end
    local who=occupant(point,1.2)
    if who~=false and (not j.h or who~=j.h) then return nil end
    return {identity=identity,position=pos,headingRadians=angle,pointPosition=point,point="motel_bin/front",
        model=hash:lower(),kind="bin",objectId=bin.id,scenario=bin.fixture.scenario,epoch=owner.epoch,
        frame=n,active=true,unique=true,existing=true,fresh=true,occupant=if who then j.ticket else false}
end
local function exact(h,id) return call("PED::IS_PED_USING_SCENARIO_HASH","h,u32->b",h,id) end
local function any(h) return call("PED::IS_PED_USING_ANY_SCENARIO","h,b->b",h,false) end
-- A precondition that refused before any task call is a known no-op.
-- Let errors from actual task calls propagate to the ownership guard.
local function issue(owner,t,dispatch)
    local sent=false
    return owner:write(t,function(h)
        sent=dispatch(h)
        return true
    end) and sent
end
local function task(h,id,q,angle)
    call("TASK::TASK_START_SCENARIO_AT_POSITION","h,u32,v3,f32,i32,b,b,u32,f32,b->",
        h,id,q[1],q[2],q[3],angle,0,false,false,0,0.0,true)
    return true
end
-- Measure the hand over the lid independently of the two scenario flags.
local function reach(h)
    for _,name in ipairs({"SKEL_L_Hand","SKEL_R_Hand"}) do
        local i=call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",h,vise.joaat(name))
        if type(i)~="number" or i<=0 or i>=512 then continue end
        local x,y,z=call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",h,i)
        if not libs.geometry.point({x,y,z}) then continue end
        local dz=math.abs(z-66.868)
        if distance(x,y,bin.position)<.20 and dz<.08 then return dz end
    end
end
local function released()
    return not next(seats.claims) and not next(seats.occupied) and not next(seats.users)
        and not seats:available(spot.id,1)
end
function trial.close()
    seats:observe(bin.id,nil)
    return released()
end
function trial.afterDrain()
    local p=call("PLAYER::PLAYER_PED_ID","->h")
    if valid(p) and inspect(p) and occupant(slot.position,1.2)==false and released() then
        log("after drain unchanged free "..identity)
    else log("postcondition unverified") end
end
function trial.step(owner,jobs,age)
    if age>42 then return "timeout "..phase end
    local j=jobs[1]
    if not j or #jobs~=1 then return "shortfall" end
    if not j.h then
        local ok,why=owner:poll(j.ticket)
        if not ok then return if why=="pending" then nil else why or "failed" end
        j.h=owner.ledger.bindings[j.ticket.memberId].handle
        started=age
    end
    local h,t=j.h,j.ticket
    local p=call("PLAYER::PLAYER_PED_ID","->h")
    if not owner:owns(t) or not valid(h) or not valid(p) or not nearby(p)
        or call("ENTITY::IS_ENTITY_DEAD","h->b",h)~=false then return "lost" end
    local n=frame()
    if n==last then return end
    if last and n<last then return "frame change" end
    last=n
    local raw=observe(owner,j,n)
    if not raw then return "fixture lost or occupied" end
    local x,y,z=coords(h)
    local facing=heading(h)
    local gap=distance(x,y,slot.position)
    local aligned=gap<.22 and math.abs(z-bz-.85)<.32 and math.cos(facing-slot.headingRadians)>.96
    if phase=="prepare" then
        if age-started<.5 then return end
        if distance(x,y,slot.approach)>.6 or any(h)~=false or not seats:observe(bin.id,raw,owner.epoch) then
            return "unsafe start"
        end
        token=seats:reserve(spot.id,1)
        if not token then return "reservation failed" end
        actor={ticket=t,sample={},task={phase="perform"}}
        seats.users[token]=actor
        local function dispatch(ped)
            local now=libs.fixtures.read(bin,observe(owner,j,n,p),owner.epoch)
            if not libs.fixtures.matches(now,token.fixture) or now.occupant~=false
                or not libs.fixtures.aligned(now,slot) or frame()~=n or any(ped)~=false then return false end
            return task(ped,lean,slot.position,slot.headingRadians)
        end
        if not issue(owner,t,dispatch) then return "dispatch refused" end
        phase,started="use",age
        log("dispatched to free point")
    elseif phase=="use" then
        if not seats:observe(bin.id,raw,owner.epoch) or not seats.claims[token] then return "reservation lost" end
        local match=exact(h,lean)
        if n%30==0 then
            log(string.format("gap=%.3f occupied=%s exact=%s posed=%s reach=%d",
                gap,tostring(raw.occupant==t),tostring(match),tostring(any(h)),contacts))
        end
        -- Give a pose that started within eight seconds its full dwell.
        if (not first and age-started>8) or age-started>9.5 then return "use unconfirmed" end
        if match~=true or not aligned or any(h)~=true or frame()~=n then
            if first then return "activity interrupted" end
            return
        end
        actor.sample.interaction={task=actor.task,point="motel_bin/front",identity=identity,
            scenario=bin.fixture.scenario,frame=n}
        if not libs.fixtures.using(seats.samples[bin.id],actor) then return end
        actor.usingFixture=true
        local dz=reach(h)
        if not dz or frame()~=n then
            first,contacts,maxHeightError=nil,0,0
            return
        end
        contacts+=1
        maxHeightError=math.max(maxHeightError,dz)
        if not first then
            first=age
            log(string.format("pose at %.3f",age-started))
        end
        if age-first<spot.durationSeconds[1] or contacts<5 then return end
        log(string.format("confirmed frames=%d duration=%.3f maxHeightError=%.3f",contacts,age-first,maxHeightError))
        seats:observe(bin.id,nil,owner.epoch)
        if not released() or spot.fallback~="solo" then return "withdrawal failed" end
        if not issue(owner,t,function(ped)
            if exact(ped,lean)~=true or occupant(slot.position,1.2)~=ped or not inspect() then return false end
            call("TASK::CLEAR_PED_TASKS","h,b->",ped,true)
            return true
        end) then return "stop refused" end
        log("withdrawn keys=0")
        phase,started="stop",age
    elseif phase=="stop" then
        if age-started>5 then return "stop timeout" end
        if exact(h,lean)~=false or any(h)~=false then return end
        if not issue(owner,t,function(ped)
            if any(ped)~=false or not ground(slot.approach) or occupant(slot.approach,1.2)~=false then return false end
            local a=slot.approach
            call("TASK::TASK_GO_TO_COORD_ANY_MEANS","h,v3,f32,h,b,u32,f32->",
                ped,a[1],a[2],a[3],1.0,string.rep("\0",16),false,1065091,-1.0)
            return true
        end) then return "fallback refused" end
        phase,started="leave",age
    elseif phase=="leave" then
        if age-started>8 then return "departure timeout" end
        if n%30==0 then log(string.format("departing gap=%.3f",distance(x,y,slot.approach))) end
        if raw.occupant~=false or distance(x,y,slot.approach)>.35 or math.abs(z-bz-.85)>.32 then return end
        if not issue(owner,t,function(ped)
            if any(ped)~=false or exact(ped,lean)~=false or not released() then return false end
            call("TASK::TASK_START_SCENARIO_IN_PLACE_HASH","h,u32,i32,b,u32,f32,b->",
                ped,watch,15000,true,0,0.0,false)
            return true
        end) then return "watch refused" end
        log("point free, starting solo watch")
        phase,started,first="watch",age,nil
    elseif phase=="watch" then
        if age-started>14 then return "fallback timeout" end
        if n%30==0 then log(string.format("watch gap=%.3f exact=%s posed=%s",distance(x,y,slot.approach),
            tostring(exact(h,watch)),tostring(any(h)))) end
        if raw.occupant==false and distance(x,y,slot.approach)<.5 and math.abs(z-bz-.85)<.32
            and exact(h,lean)==false and exact(h,watch)==true and any(h)==true and released() then
            first=first or age
            if age-first>=1 then
                log(string.format("guard duration=%.3f gap=%.3f pointDistance=%.3f",age-first,distance(x,y,slot.approach),gap))
                return "solo watch confirmed, point free"
            end
        else first=nil end
    end
end
return trial

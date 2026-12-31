-- Bundled only into a disarmed, single-use field diagnostic. Every ped write
-- is guarded by the tracked transport, even after the creation ID is freed.
local call=vise.native.call
local trial={}
local function log(s) vise.log("[KukuMember] "..mode.." "..s) end
local function valid(h) return type(h)=="string" and #h==16 and h~=string.rep("\0",16) end
local leases,request,seats,claim={},nil,nil,nil
local function release()
    local h=request
    request=nil
    if h then
        local ok=pcall(call,"MISC::_RELEASE_OUTFIT_REQUEST","h->",h)
        log("request release call="..tostring(ok))
        return ok
    end
    return true
end
function trial.close()
    if claim then
        assert(seats:release(claim))
        claim=nil
        log("slots free="..tostring(not next(seats.occupied) and not next(seats.claims)))
    end
    for i=#leases,1,-1 do
        local id=table.remove(leases)
        local ok=pcall(call,"MISC::_RELEASE_OUTFIT_COLLECTION","u32->",id)
        log("collection "..id.." release call="..tostring(ok))
    end
    release()
end
local function copy(h)
    local id=call("MISC::_REQUEST_OUTFIT_COLLECTION","->u32")
    assert(type(id)=="number" and id%65536~=65535,"collection refused")
    table.insert(leases,id)
    assert(call("MISC::_COPY_PED_OUTFIT_TO_COLLECTION","h,u32->b",h,id)==true,"copy failed")
    return id
end
local function items(id)
    local t={}
    for i=0,127 do
        local item=call("VISE::_GET_OUTFIT_COLLECTION_ITEM","i32,i32->u64",id,i)
        if item=="0x0000000000000000" then
            assert(#t>0,"empty collection")
            table.sort(t)
            return table.concat(t),#t
        end
        assert(type(item)=="string" and #item==18,"unreadable item")
        table.insert(t,item)
    end
    error("item limit")
end
local step,frame,model,outfit,before,collection,prior="start",0
local function look(tracker,t,h)
    if step=="start" then
        if call("PED::IS_PED_READY_TO_RENDER","h->b",h)~=true then return end
        model=call("ENTITY::GET_ENTITY_MODEL","h->u64",h)
        outfit=call("PED::_GET_EQUIPPED_OUTFIT_FOR_PED","h->u32",h)
        collection=copy(h)
        local count
        before,count=items(collection)
        log(string.format("default model=%s outfit=0x%08X items=%d",model,outfit,count))
        if outfit==0 or outfit==4294967295 then return "no outfit" end
        if mode=="retry" then
            -- Both hashes were observed as defaults on the exact model in
            -- this diagnostic. Discard the cancelled result without applying it.
            assert(model=="0xFD8BE3600D59CC8B")
            local other=if outfit==0x6709FC7C then 0x6B1A931D else 0x6709FC7C
            request=call("VISE::_REQUEST_MODEL_OUTFIT","u64,u32->h",model,other)
            if not valid(request) then request=nil return "refused" end
            local loaded=call("MISC::_HAS_OUTFIT_REQUEST_LOADED","h->b",request)
            log(string.format("cancel target=0x%08X loaded=%s",other,tostring(loaded)))
            step="discard"
            return
        end
        step="request"
    end
    if step=="discard" then
        if call("MISC::_HAS_OUTFIT_REQUEST_LOADED","h->b",request)~=true then return end
        prior=request
        if not release() then return "cancel failed" end
        log("discarded frame="..frame.." writes="..tracker.guard.writes)
        if call("PED::_GET_EQUIPPED_OUTFIT_FOR_PED","h->u32",h)~=outfit then return "unexpected change" end
        step="request"
        return
    end
    if step=="request" then
        if call("VISE::_LOAD_OUTFIT_COLLECTION","u32->b",collection)~=true then return "load refused" end
        request=call("VISE::_REQUEST_MODEL_OUTFIT","u64,u32->h",model,outfit)
        if not valid(request) then request=nil return "refused" end
        if prior then log("retry sameHandle="..tostring(request==prior)) end
        step="poll"
        return
    end
    if step=="poll" then
        local a=call("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION","u32->h",collection)
        if not valid(a) or call("MISC::_HAS_OUTFIT_REQUEST_LOADED","h->b",a)~=true
            or call("MISC::_HAS_OUTFIT_REQUEST_LOADED","h->b",request)~=true then return end
        if items(collection)~=before or items(copy(h))~=before then return "pre-apply mismatch" end
        local result
        local ok=tracker:write(t,function(ped)
            result=call("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED","h,h,b->b",ped,request,false)
            return type(result)=="boolean"
        end)
        log("both loaded frame="..frame.." apply="..tostring(result))
        if not ok or not result then return "apply unconfirmed" end
        step="verify"
        frame=0
        return
    end
    if frame<45 or call("PED::IS_PED_READY_TO_RENDER","h->b",h)~=true then return end
    local after,count=items(copy(h))
    local actual=call("PED::_GET_EQUIPPED_OUTFIT_FOR_PED","h->u32",h)
    local same=actual==outfit
    log(string.format("readback items=%d allMatched=%s outfit=0x%08X",count,tostring(after==before),actual))
    if step=="verify" and same and after==before then
        trial.close()
        step,frame="after-release",0
        return
    end
    return if after==before and same then "confirmed" else "changed"
end

local initial,maximum,started,active,finished
local function health(tracker,t,h)
    local function hp() return call("ENTITY::GET_ENTITY_HEALTH","h->i32",h) end
    local function set(value)
        assert(tracker:write(t,function(ped)
            call("ENTITY::SET_ENTITY_HEALTH","h,i32,u64,u64,b,b->",ped,value,
                "0x0000000000000000","0x0000000000000000",false,false)
            return true
        end))
        log("requested="..value.." immediate="..hp())
    end
    if frame==1 then
        initial=hp()
        maximum=call("ENTITY::GET_ENTITY_MAX_HEALTH","h,b->i32",h,false)
        log("initial="..initial.." maximum="..maximum)
        if initial~=maximum or maximum<100 or maximum>500 then return "unsupported range" end
        set(maximum-5)
    elseif frame==10 then
        log("below cap readback="..hp())
        if hp()~=maximum-5 then return "lower value unconfirmed" end
        set(maximum+5)
    elseif frame==20 then
        log("above cap readback="..hp().." max="..call("ENTITY::GET_ENTITY_MAX_HEALTH","h,b->i32",h,false))
        set(initial)
    elseif frame>=30 then
        local id=0x5C7082E0
        local now=call("MISC::GET_GAME_TIMER","->i32")
        local any=call("PED::IS_PED_USING_ANY_SCENARIO","h,b->b",h,false)
        local exact=call("PED::IS_PED_USING_SCENARIO_HASH","h,u32->b",h,id)
        if not started then
            log("restored="..hp().." max="..call("ENTITY::GET_ENTITY_MAX_HEALTH","h,b->i32",h,false)
                .." baselineScenario="..tostring(any))
            if hp()~=initial or any~=false or exact~=false then return "not idle" end
            started=now
            assert(tracker:write(t,function(ped)
                call("TASK::TASK_START_SCENARIO_IN_PLACE_HASH","h,u32,i32,b,u32,f32,b->",ped,id,3000,true,0,0.0,false)
                return true
            end))
        elseif exact and any and not active then
            active=now
            log("using exact scenario after "..(now-started).."ms")
        elseif active and any==false and exact==false then
            finished=finished or now
            if now-finished>=1000 then
                log("baseline resumed after "..(finished-started).."ms stable="..(now-finished).."ms hp="..hp())
                return "expired"
            end
        else
            finished=nil
        end
        if now-started>14000 then return "expiry unconfirmed" end
    end
end

local function placement(jobs)
    if frame~=45 then return end
    local points={}
    for i,j in ipairs(jobs) do
        local p=j.ticket.position
        local x,y,z=call("ENTITY::GET_ENTITY_COORDS","h,b->v3",j.h,true)
        local height=buffer.create(4)
        if call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD","v3,buf,buf->b",x,y,z+2,height,buffer.create(16))~=true then
            return "unknown floor"
        end
        local floor=buffer.readf32(height,0)
        local err=math.sqrt((x-p[1])^2+(y-p[2])^2)
        local air=call("ENTITY::IS_ENTITY_IN_AIR","h->b",j.h)
        log(string.format("actor=%d horizontal=%.3f center=%.3f floor=%.3f delta=%.3f air=%s",
            i,err,z,floor,floor-p[3],tostring(air)))
        if err>1.5 or math.abs(floor-p[3])>0.35 or air~=false or math.abs(z-floor)>1.7 then return "floor mismatch" end
        points[i]={x,y}
    end
    local d=math.sqrt((points[1][1]-points[2][1])^2+(points[1][2]-points[2][2])^2)
    log(string.format("requested=2 pending=0 present=2 quarantined=0 spacing=%.3f",d))
    return if d>=4 then "placed" else "spacing failed"
end

local function position(h)
    local x,y,z=call("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)
    return {x,y,z}
end
local function distance(a,b)
    return math.sqrt((a[1]-b[1])^2+(a[2]-b[2])^2)
end
local function destination(x,y,z)
    local buf=buffer.create(4)
    if call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD","v3,buf,buf->b",x,y,z+2,buf,buffer.create(16))~=true
        or call("PATH::IS_NAVMESH_LOADED_IN_AREA","v3,v3->b",x-2,y-2,z-2,x+2,y+2,z+2)~=true
        or call("PATH::IS_POINT_ON_ROAD","v3->b",x,y,z)~=false then return nil end
    local floor=buffer.readf32(buf,0)
    if math.abs(floor-z)>0.35 then return nil end
    return {x,y,floor}
end
local function task(tracker,j,name,sig,...)
    local args=table.pack(...)
    assert(tracker:write(j.ticket,function(ped)
        call("TASK::"..name,sig,ped,table.unpack(args,1,args.n))
        return true
    end),"task not confirmed")
end
local function walk(tracker,j,p)
    task(tracker,j,"TASK_GO_TO_COORD_ANY_MEANS","h,v3,f32,h,b,u32,f32->",
        p[1],p[2],p[3],1.0,string.rep("\0",16),false,1065091,-1.0)
end
local peak,moving,pauses,lastPause=0,0,0,nil
local function movement(tracker,j,now)
    local p=j.ticket.position
    local pos=position(j.h)
    if not started then
        started=now
        if mode=="wander" then
            task(tracker,j,"TASK_WANDER_IN_AREA","h,v3,f32,f32,f32,b->",p[1],p[2],p[3],6.0,2.0,3.0,false)
        else
            j.goal=destination(p[1],p[2]+3,p[3])
            if not j.goal then return "blocked destination" end
            walk(tracker,j,j.goal)
            log(string.format("start distance=%.3f",distance(pos,j.goal)))
        end
    end
    local elapsed=now-started
    if mode=="wander" then
        local d=distance(p,pos)
        peak=math.max(peak,d)
        local speed=call("ENTITY::GET_ENTITY_SPEED","h->f32",j.h)
        if speed>0.4 then
            moving+=1
            if lastPause and now-lastPause>=500 then
                pauses+=1
                log("pause ms="..(now-lastPause))
            end
            lastPause=nil
        elseif speed<0.1 and moving>5 then lastPause=lastPause or now end
        if d>8 or elapsed>=17000 then
            log(string.format("radius=6 peak=%.3f movingTicks=%d pauses=%d",peak,moving,pauses))
            return if peak<=6 and peak>1 and moving>20 then "bounded" else "wander unconfirmed"
        end
        return
    end
    local d=distance(pos,j.goal)
    if frame%60==0 then log(string.format("at=%d remaining=%.3f",elapsed,d)) end
    if d<=0.55 and math.abs(pos[3]-j.goal[3])<1.7 and not finished then
        finished=now
        log(string.format("arrival=%d error=%.3f",elapsed,d))
    end
    if finished and d>0.75 then return "interrupted dwell" end
    if finished and now-finished>=1500 then
        log("dwell ms="..(now-finished))
        if step=="back" then return "route complete" end
        step,finished,j.goal="back",nil,p
        walk(tracker,j,p)
    end
    if elapsed>18000 then return "route stalled" end
end

local function social(tracker,jobs,now)
    local a,b=jobs[1],jobs[2]
    local id=0x2D4B22B4
    local function facing(j,other)
        local p,q=position(j.h),position(other.h)
        local desired=math.atan2(p[1]-q[1],q[2]-p[2])
        return math.cos(call("ENTITY::GET_ENTITY_HEADING","h->f32",j.h)-desired)>0.90
    end
    local function dancing(j)
        return call("PED::IS_PED_USING_SCENARIO_HASH","h,u32->b",j.h,id)==true
    end
    if not started then
        started=now
        local slots={}
        for i,j in ipairs(jobs) do
            local p,q=j.ticket.position,jobs[3-i].ticket.position
            local goal=destination(p[1]*0.75+q[1]*0.25,p[2]*0.75+q[2]*0.25,p[3])
            if not goal then return "no destination" end
            slots[i]={id="slot_"..i,position=goal}
        end
        if distance(slots[1].position,slots[2].position)<1.8 then return "too close" end
        seats=libs.activities.new({id="test",objects={},activitySpots={
            {id="dance",capacity=2,requiresPartner=true,slots=slots}}})
        claim=assert(seats:reserve("dance",2))
        for i,j in ipairs(jobs) do walk(tracker,j,claim.slots[i].position) end
        log(string.format("approach reserved=2 spacing=%.3f",distance(slots[1].position,slots[2].position)))
        step="arrive"
        return
    end
    if now-started>23000 then return "timeout "..step end
    local da=distance(position(a.h),claim.slots[1].position)
    local db=distance(position(b.h),claim.slots[2].position)
    if step=="arrive" then
        if da>0.5 or db>0.5 then return end
        log(string.format("arrived errors=%.3f,%.3f",da,db))
        for i,j in ipairs(jobs) do
            local p=position(jobs[3-i].h)
            task(tracker,j,"TASK_TURN_PED_TO_FACE_COORD","h,v3,i32->",p[1],p[2],p[3],3000)
        end
        step="align"
    elseif step=="align" then
        if da>0.75 or db>0.75 then return "displaced" end
        if not facing(a,b) or not facing(b,a) then return end
        log("mutual facing confirmed")
        for _,j in ipairs(jobs) do
            task(tracker,j,"TASK_START_SCENARIO_IN_PLACE_HASH","h,u32,i32,b,u32,f32,b->",id,12000,true,0,0.0,false)
        end
        step="dance"
    elseif step=="dance" then
        if not dancing(a) or not dancing(b) then active=nil return end
        active=active or now
        if now-active>=1000 then
            log("both using dance ms="..(now-active))
            task(tracker,a,"CLEAR_PED_TASKS","h,b->",true)
            step="interrupt"
        end
    elseif step=="interrupt" and not dancing(a) then
        if dancing(b) then task(tracker,b,"CLEAR_PED_TASKS","h,b->",true) end
        step="release"
    elseif step=="release" and not dancing(a) and not dancing(b) then
        return "both stopped"
    end
end

-- A tracked walker is the moving observer. Never teleport the player or
-- advance the game clock to force a transition.
local watch,zone,entries,exits,switched={},nil,0,0,false
local function schedule(tracker,j,now)
    local p,pos=j.ticket.position,position(j.h)
    local minute=call("CLOCK::GET_CLOCK_HOURS","->i32")*60+call("CLOCK::GET_CLOCK_MINUTES","->i32")
    if minute<0 or minute>=1440 then return "clock unavailable" end
    if not zone then
        j.goal=destination(p[1],p[2]+3,p[3])
        if not j.goal then return "blocked" end
        zone={revision=1,boundary={type="circle",center=p,radius=1,minZ=p[3]-2,maxZ=p[3]+2},
            population={activationDistance=1.2,deactivationDistance=2,deactivationDelaySeconds=0.3,target=1,max=2},
            windows={{startMinute=(minute+1)%1440,endMinute=(minute+61)%1440,profile="busy",target=2}}}
        walk(tracker,j,j.goal)
        log("start minute="..minute)
    end
    local state=libs.geometry.observe(watch,zone,pos,now)
    local count,profile=libs.activities.target(watch,zone,now,minute,nil,false)
    if state=="activate" then entries+=1 elseif state=="retire" then exits+=1 end
    if state=="activate" or state=="retire" or j.profile~=profile or j.count~=count then
        log(string.format("%s minute=%d %s target=%d entries=%d exits=%d",state,minute,profile,count,entries,exits))
        j.profile,j.count=profile,count
    end
    if profile=="busy" and count==2 and watch.ready then switched=true end
    if distance(pos,j.goal)>0.6 then finished=nil return end
    finished=finished or now
    local delay=if exits==1 and entries==2 then 2600 else 1200
    if now-finished<delay then return end
    log("pause ms="..(now-finished))
    if exits==2 then return if switched and entries==2 then "schedule observed" else "incomplete" end
    j.goal=if entries==exits then p else destination(p[1],p[2]+3,p[3])
    if not j.goal then return "blocked" end
    walk(tracker,j,j.goal)
    finished=nil
end

-- Interrupt a real walk, then use a fixed route through the player's
-- exclusion radius. Recheck the obstruction without ever walking into it.
local controller,job,checks=nil,nil,0
local function blocked(tracker,j,now)
    local pos,p=position(j.h),j.ticket.position
    if not started then
        started=now
        j.goal=destination(p[1],p[2]+3,p[3])
        if not j.goal then return "no destination" end
        walk(tracker,j,j.goal)
        return
    end
    if step=="start" then
        if distance(pos,p)<0.6 or call("ENTITY::GET_ENTITY_SPEED","h->f32",j.h)<0.4 then return end
        if distance(pos,j.goal)<1.5 then return "too late" end
        task(tracker,j,"CLEAR_PED_TASKS","h,b->",true)
        log(string.format("interrupt progress=%.3f",distance(pos,p)))
        step="stop"
        return
    end
    if step=="stop" then
        if call("ENTITY::GET_ENTITY_SPEED","h->f32",j.h)>0.1 then finished=nil return end
        finished=finished or now
        if now-finished<500 then return end
        if distance(pos,j.goal)<1 then return "already arrived" end
        local target=position(call("PLAYER::PLAYER_PED_ID","->h"))
        local field={}
        function field:read(ticket,op)
            assert(op=="sense" and tracker:owns(ticket))
            local d=distance(target,position(call("PLAYER::PLAYER_PED_ID","->h")))
            return {task=false,interrupted=false,position=position(j.h),blocked=d<2}
        end
        function field:perform() error("unexpected dispatch") end
        controller=libs.routines.new(field,{id=j.ticket.territoryId,objects={},activitySpots={},
            routes={{id="test",style="stop",points={{position=target},{position=p}}}},
            roaming={mode="route",routeId="test"},windows={},revision=1,
            boundary={type="circle",center=p,radius=6,minZ=p[3]-2,maxZ=p[3]+2},
            population={target=1,activationDistance=6,deactivationDistance=8,deactivationDelaySeconds=1}},42)
        controller:observe(now,pos)
        job=assert(controller:start({j.ticket}))
        step="retry"
        log(string.format("stopped short by %.3f",distance(pos,j.goal)))
    end
    controller:observe(now,pos)
    local due=not job.retryAt or now>=job.retryAt
    local status=controller:step(job)
    if due then
        checks+=1
        log(string.format("occupied check=%d status=%s time=%d",checks,status,now))
    end
    if job.done then
        if status=="exhausted" and checks==3 and not next(controller.busy)
            and controller:step(job)=="exhausted" then return "blocked safely" end
        return "unexpected "..status
    end
end

function trial.step(tracker,jobs,age,count)
    if age>30 then return "timeout" end
    if #jobs~=count then return "shortfall" end
    for _,j in ipairs(jobs) do
        local e=tracker.byTicket[j.ticket]
        if not e then return "missing" end
        if e.status=="pending" then
            local ok,why=tracker:poll(j.ticket)
            if not ok then return if why=="pending" then nil else why or "failed" end
            j.h=e.handle
            log("bound "..tracker.ledger.bindings[j.ticket.memberId].identity)
        end
        if not tracker:owns(j.ticket) or not valid(j.h) then return "lost" end
    end
    frame+=1
    local t,h=jobs[1].ticket,jobs[1].h
    if mode=="look" or mode=="retry" then return look(tracker,t,h) end
    if mode=="health" then return health(tracker,t,h) end
    if mode=="site" then return placement(jobs) end
    if mode=="blocked" then return blocked(tracker,jobs[1],call("MISC::GET_GAME_TIMER","->i32")) end
    if mode=="schedule" then return schedule(tracker,jobs[1],call("MISC::GET_GAME_TIMER","->i32")) end
    if mode=="social" then return social(tracker,jobs,call("MISC::GET_GAME_TIMER","->i32")) end
    if mode=="wander" or mode=="route" then
        return movement(tracker,jobs[1],call("MISC::GET_GAME_TIMER","->i32"))
    end
    return "unsupported"
end
return trial

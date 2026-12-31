-- Run via placement_bundle.mjs. Dry run only, deliberately no dispatcher.
local api=vise.native
local call=api.call
local function log(s) vise.log("[KukuSite1] "..s) end
local function ground(p)
    local x,y,z=p[1],p[2],p[3]
    local height=buffer.create(4)
    if call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD","v3,buf,buf->b",
        x,y,z+2,height,buffer.create(16))~=true then return nil end
    local gz=buffer.readf32(height,0)
    if not modules.geometry.finite(gz) then return nil end
    return gz
end
local function run()
    local h=call("PLAYER::PLAYER_PED_ID","->h")
    if not api.handle_valid(h) or not call("ENTITY::DOES_ENTITY_EXIST","h->b",h)
        or call("PED::IS_PED_A_PLAYER","h->b",h)~=true
        or call("CLOCK::_IS_CLOCK_PAUSED","->b")~=false
        or call("MISC::_GET_PAUSE_STATE_FLAGS","->b")~=false then return log("unavailable") end
    local x,y,z=call("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)
    local center={x,y,z}
    if not modules.geometry.point(center) then return log("no position") end
    local base=ground(center)
    if not base or math.abs(base-z)>1.7 then return log("unknown floor") end
    local function probe(p)
        local height=ground(p)
        if not height then return nil end
        local a,b=p[1],p[2]
        local nav=call("PATH::IS_NAVMESH_LOADED_IN_AREA","v3,v3->b",a-2,b-2,height-2,a+2,b+2,height+2)
        local occupied=call("PED::GET_CLOSEST_PED","v3,f32,b,b,buf,b,b,b,b->b",
            a,b,height,2.5,true,true,buffer.create(16),true,true,true,true)
        local road=call("PATH::IS_POINT_ON_ROAD","v3->b",a,b,height)
        -- Conservative prefilter only. No claim of a complete collision check.
        return {status="exact",z=height,ground=true,floor=math.abs(height-base)<0.35,
            traversal=nav==true and occupied==false and road==false and modules.geometry.distance(p,center)>2.5}
    end
    local def={id="field",population={target=3,max=3},spawnAnchors={},
        boundary={type="circle",center=center,radius=8,minZ=base-0.4,maxZ=base+0.4}}
    local function anchor(id,dx,dy)
        return {id=id,position={x+dx,y+dy,z},capacity=1,weight=1,spacing=3,groundPolicy="probe",headingRadians=0}
    end
    local function allocate(anchors)
        def.spawnAnchors=anchors
        local ledger=modules.placement.new(3)
        local tickets,reports=ledger:allocate({{def=def,watch={ready=true},live=true,
            members={{id="one"},{id="two"},{id="three"}}}},3,probe)
        for _,t in ipairs(tickets) do
            log(string.format("anchor=%s xyz=%.3f,%.3f,%.3f",t.anchorId,t.position[1],t.position[2],t.position[3]))
        end
        log("requested=3 reserved="..ledger.count.." shortfall="..reports.field.unplaced
            .." blocked="..tostring(reports.field.reasons["path-unverified"])
            .." spacing="..tostring(reports.field.reasons.spacing))
        for _,t in ipairs(tickets) do assert(ledger:update(t,"failed")) end
        log("remaining="..ledger.count.." dispatched=0")
        return tickets
    end
    log(string.format("origin=%.3f,%.3f,%.3f ground=%.3f",x,y,z,base))
    assert(#allocate({anchor("player",0,0)})==0)
    local anchors={}
    for i=0,7 do
        local angle=i*math.pi/4
        table.insert(anchors,anchor("point_"..i,4*math.cos(angle),4*math.sin(angle)))
    end
    local selected=allocate(anchors)
    if #selected>=1 then
        local p=selected[1].position
        local duplicates=allocate({anchor("a",p[1]-x,p[2]-y),anchor("b",p[1]-x,p[2]-y)})
        assert(#duplicates<=1)
    end
end
local once=false
vise.on_tick(function()
    if once or not api.available() then return end
    once=true
    local ok,reason=pcall(run)
    log("end ok="..tostring(ok).." reason="..tostring(reason))
end)

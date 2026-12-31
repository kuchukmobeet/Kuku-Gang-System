-- One tracked camera on one tracked non-player. Included only in the
-- disarmed diagnostic bundle. No lookup by vicinity or object enumeration.
local trial={}
local api=vise.native
local call=api.call
local check=libs.generation.preflight(vise.events)
local lifetime=libs.generation.object(vise.events)
local name="prop_am_camera_action_01a"
local required={
    ["VISE::_CREATE_OBJECT_TRACKED"]="5649534554524F31",
    ["VISE::_CREATE_RESULT"]="5649534554525231",
    ["VISE::_CREATE_RELEASE"]="5649534554525831",
    ["ENTITY::IS_ENTITY_AN_OBJECT"]="5C8A0210F5D85AB9",
    ["ENTITY::DOES_ENTITY_EXIST"]="D1F0E9882BD42914",
    ["ENTITY::GET_ENTITY_MODEL"]="6DEF2C9A2589560C",
    ["ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT"]="341ECCCD9DD4E67F",
    ["ENTITY::ATTACH_ENTITY_TO_ENTITY"]="54F86920946442C7",
    ["ENTITY::IS_ENTITY_ATTACHED"]="40A63F48119529C5",
    ["ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY"]="6B68FAC1EAB5C3AD",
    ["ENTITY::DETACH_ENTITY"]="4071352C9B321629",
    ["OBJECT::DELETE_OBJECT"]="78DD3D9C6CE6EBD9",
}
local function log(s) vise.log("[KukuProp] "..s) end
local function frame() return call("MISC::GET_FRAME_COUNT","->i32") end
local function valid(h)
    return type(h)=="string" and #h==16 and h~=string.rep("\0",16) and api.handle_valid(h)==true
end
local hash,streaming,tracker,ticket,ped,queue,token
local id,handle,identity,status,last,attachedFrame
local ticks,attached,issued,released,pins,unpins,deletes=0,0,0,0,0,0,0
local adapter={}

function trial.ready()
    if not check() or type(vise.mm3_64)~="function" then return false end
    for key,expected in pairs(required) do
        if api.resolve(key)~="0x"..expected then return false end
    end
    hash=vise.mm3_64(name)
    return type(hash)=="string" and #hash==18 and hash:match("^0x%x+$")~=nil
        and hash~="0x0000000000000000" and call("STREAMING::IS_MODEL_VALID","u64->b",hash)==true
        and call("STREAMING::IS_MODEL_A_PED","u64->b",hash)==false
end

local function current(t,h)
    return t==ticket and h==ped and tracker:owns(ticket)
end
local function inspect()
    if not current(ticket,ped) or not valid(handle) or not identity or lifetime(handle)~=identity
        or call("ENTITY::DOES_ENTITY_EXIST","h->b",handle)~=true
        or call("ENTITY::IS_ENTITY_AN_OBJECT","h->b",handle)~=true
        or call("ENTITY::GET_ENTITY_MODEL","h->u64",handle)~=hash
        or call("ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT","h->b",handle)~=true then return nil end
    local linked=call("ENTITY::IS_ENTITY_ATTACHED","h->b",handle)
    local ours=call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","h,h->b",handle,ped)
    if linked~=ours or type(ours)~="boolean" or lifetime(handle)~=identity or not current(ticket,ped) then return nil end
    return if ours then "attached" else "free"
end

function adapter.submitProp(t,key,model)
    if t~=ticket or model~=name or issued~=0 or not tracker:owns(ticket)
        or call("STREAMING::HAS_MODEL_LOADED","u64->b",hash)~=true then return false end
    issued+=1
    token=key
    local p=t.position
    id=call("VISE::_CREATE_OBJECT_TRACKED","u64,v3,b->u32",hash,p[1]+0.5,p[2],p[3]+0.5,false)
    if id==0 then return false end
    return id
end

function adapter.propResult(t,request,key)
    if t~=ticket or request~=id or key~=token or released~=0 then return nil end
    local code,h=call("VISE::_CREATE_RESULT","u32->i32,h",id)
    local reply={request=id,token=key}
    if code==1 and not valid(h) then reply.status="pending"
    elseif code==3 and not valid(h) then reply.status,reply.noEntity="failed",true
    elseif code==2 and valid(h) and h~=ped then
        handle,identity=h,lifetime(h)
        if not identity or inspect()~="free" then return nil end
        reply.status,reply.identity,reply.handle="ready",identity,h
    else return nil end
    return reply
end

function adapter.releasePropRequest(t,h,request,key)
    if not current(t,h) or request~=id or key~=token or released~=0 then return false end
    local code,again=call("VISE::_CREATE_RESULT","u32->i32,h",id)
    if handle then
        if code~=2 or again~=handle or inspect()~="free" then return false end
    elseif code~=3 or valid(again) then return false end
    if call("VISE::_CREATE_RELEASE","u32->b",id)~=true then return false end
    released+=1
    return true
end

function adapter.propEvidence(t,stamp,obj)
    if t~=ticket or stamp~=identity or obj~=handle then return nil end
    local state=inspect()
    if not state then return nil end
    local binding=tracker.ledger.bindings[t.memberId]
    return {frame=frame(),epoch=tracker.epoch,identity=identity,handle=handle,model=name,
        kind="object",owned=true,exists=true,parent=if state=="attached" then ped else false,
        parentIdentity=if state=="attached" then binding.identity else nil}
end

local function allow(state,t,h,stamp,obj,model)
    return released==1 and stamp==identity and obj==handle and model==name and current(t,h) and inspect()==state
end
function adapter.attach(...)
    if pins~=0 or not allow("free",...) then return false end
    pins+=1
    call("ENTITY::ATTACH_ENTITY_TO_ENTITY","h,h,i32,v3,v3,b,b,b,b,i32->",
        handle,ped,-1,0.0,0.28,0.15,0,0,0,false,false,false,false,2)
    return true
end
function adapter.detach(...)
    if pins~=1 or unpins~=0 or not allow("attached",...) then return false end
    unpins+=1
    call("ENTITY::DETACH_ENTITY","h,b,b->",handle,false,false)
    return true
end
function adapter.retireProp(...)
    if deletes~=0 or pins~=unpins or not allow("free",...) then return false end
    deletes+=1
    call("OBJECT::DELETE_OBJECT","buf->",buffer.fromstring(handle))
    return true
end
function adapter.propState(t,stamp,obj)
    if t==ticket and stamp==identity and obj==handle and deletes==1
        and call("ENTITY::DOES_ENTITY_EXIST","h->b",obj)==false then return "missing" end
    return "unknown"
end
function adapter.propAbsence(t,stamp,obj)
    if t~=ticket or stamp~=identity or obj~=handle or deletes~=1 then return nil end
    local live,why=lifetime(obj)
    return {frame=frame(),epoch=tracker.epoch,identity=identity,handle=obj,
        replaced=live~=nil and live~=identity,exists=call("ENTITY::DOES_ENTITY_EXIST","h->b",obj),
        lifetime=why or "present"}
end

function trial.step(owner,jobs,age,count)
    ticks+=1
    if age>40 or ticks>1200 or count~=1 or #jobs~=1 then return "limit" end
    local j=jobs[1]
    if not queue then
        local ok,why=owner:poll(j.ticket)
        if not ok then return if why=="pending" then nil else why or "unbound" end
        tracker,ticket,ped=owner,j.ticket,owner.ledger.bindings[j.ticket.memberId].handle
        if not current(ticket,ped) or not check() then return "no readers" end
        queue=libs.wardrobe.new(libs.field.new(tracker,adapter),1)
        call("STREAMING::REQUEST_MODEL","u64->",hash)
        streaming=true
        return nil
    end
    if not tracker:owns(ticket) then return "ownership lost" end
    if not token then
        if age>=12 or ticks>=400 then return "stream timeout" end
        if call("STREAMING::HAS_MODEL_LOADED","u64->b",hash)~=true then return nil end
        token=queue:requestProp(ticket,name)
        if not token then return "submission stopped" end
        log("submitted one")
        return nil
    end
    local cancel=attached>=3 or age>=20 or ticks>=700
    status=queue:pollProp(ticket,token,cancel)
    if status~=last then log(status) last=status end
    if status=="attached" then
        local now=frame()
        if now~=attachedFrame then attached+=1 attachedFrame=now end
    elseif status=="held" or status=="stale" then return status
    elseif status=="empty" then
        local passed=issued==1 and released==1 and pins==1 and unpins==1 and deletes==1
            and attached>=3 and queue.queue.propCount==0
        return if passed then "prop verified" else "prop incomplete"
    end
end

function trial.close()
    local held=queue and queue.queue.propCount or 0
    log(string.format("issued=%d released=%d attach=%d samples=%d detach=%d delete=%d held=%d",
        issued,released,pins,attached,unpins,deletes,held))
    if held~=0 then return false end
    if streaming and tracker:current() then
        streaming=false
        call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED","u64->",hash)
    end
    return true
end
return trial

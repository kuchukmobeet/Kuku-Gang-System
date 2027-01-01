-- Executed only in an armed, isolated bundle. All ids and coordinates are session-local.
local lifetime=libs.generation.new(vise.events)
local count=if pair then 2 else 1
local ledger=libs.placement.new(count)
local state={sessionId=table.freeze({}),records={},owners={test="crew"}}
local issued,released,deletes,callbacks=0,0,0,0
local native={available=api.available,resolve=api.resolve,handle_valid=api.handle_valid}
function native.call(name,sig,...)
    if name==create then
        issued+=1
        if supervisor then return supervisor.issue(...) end
    end
    if name=="PED::DELETE_PED" then deletes+=1 end
    if name==release then
        local ok=call(name,sig,...)
        if ok then released+=1 end
        return ok
    end
    return call(name,sig,...)
end
-- A diagnostic world has a fixed roster and never publishes changes.
local world={state=state,physicalEpoch=table.freeze({}),subscribe=function() end}
local tracker=libs.tracked_peds.new(world,ledger,native,function() return model end,lifetime)
local keeper=libs.keeper and libs.keeper.new(tracker,vise.exports,channel)
local previous
local phase,held,age,origin,originToken="check",false,0,nil,nil
local jobs={}
local function size(t)
    local n=0
    for _ in pairs(t) do n+=1 end
    return n
end
local function unstream()
    if not held then return end
    if tracker.sealed then log("model lease quarantined") return end
    held=false
    local ok=pcall(call,"STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED","u64->",model)
    log("model release call="..tostring(ok))
end
local function finish(reason)
    phase="done"
    unstream()
    log(string.format("%s issued=%d released=%d deletes=%d gameplay=%d slots=%d requests=%d tickets=%d guard=%d handles=%d tokens=%d",
        reason,issued,released,deletes,callbacks,ledger.count,size(tracker.byId),size(tracker.byTicket),
        size(tracker.guard.requests),size(tracker.guard.handles),size(tracker.guard.identities)))
end
local function gameplay() callbacks+=1 return true end
local candidate=if libs.trial and libs.trial.site then libs.trial.site else site
local function submit()
    if player()~=origin or lifetime(origin)~=originToken then return finish("player changed") end
    local targets={candidate(origin)}
    if not targets[1] then return finish("no site") end
    if pair then
        targets[2]=site(origin,targets[1])
        if not targets[2] then return finish("no second site") end
    end
    local x,y,z=coords(origin)
    if candidate~=site then x,y,z=table.unpack(targets[1],1,3) end
    local def={id="test",boundary={type="circle",center={x,y,z},radius=6,minZ=z-2,maxZ=z+2},
        population={max=count,target=count},spawnAnchors={}}
    local members={}
    for i,pos in ipairs(targets) do
        local id="test_"..i
        local m={id=id,model=model,status="eligible",homeTerritoryId="test",factionId="crew"}
        state.records[id]={kind="resident",bindingGeneration=1,data=m}
        table.insert(members,m)
        -- site() includes a placement offset above verified ground. Use exact ground in the ledger.
        local ground={pos[1],pos[2],pos[3]-0.35}
        table.insert(def.spawnAnchors,{id=id,position=ground,weight=1,headingRadians=pos[4],
            groundPolicy="probe",capacity=1,spacing=4})
    end
    local req={def=def,sessionId=state.sessionId,members=members,live=true,watch={ready=true}}
    phase="drain"
    local tickets=ledger:allocate({req},count,function(point)
        return {status="exact",ground=true,z=point[3],floor=true,traversal=true}
    end,function(ticket)
        if keeper then
            local ok,why=keeper:submit(ticket)
            if not ok then log("submission "..tostring(why)) return ok end
            phase="custody"
            return true
        end
        local ok,id=tracker:submit(ticket)
        if not ok then log("submission "..tostring(id)) return ok end
        if libs.trial then
            table.insert(jobs,{ticket=ticket,id=id})
            phase="trial"
            local p=ticket.position
            log(string.format("reserved id=%d xyz=%.3f,%.3f,%.3f",id,p[1],p[2],p[3]))
            return true
        end
        if supervisor then
            table.insert(jobs,{ticket=ticket,id=id})
            phase="watch"
            supervisor.record(ticket,id,tracker)
            return true
        end
        local resultOk,code=pcall(call,result,"u32->i32,h",id)
        local cancelled=tracker:cancel(ticket)
        local repeated=tracker:cancel(ticket)
        table.insert(jobs,{ticket=ticket,id=id})
        local pos=ticket.position
        log(string.format("id=%d target=%.2f,%.2f,%.2f beforeCancel=%s cancelled=%s repeat=%s held=%d",
            id,pos[1],pos[2],pos[3],tostring(if resultOk then code else "unknown"),
            tostring(cancelled),tostring(repeated),ledger.count))
        return true
    end)
    log("reserved="..#tickets.." outstanding="..size(tracker.byId).." releaseBeforeDrain="..released)
    if #jobs==0 and phase~="custody" then finish(if ledger.count>0 then "quarantined" else "no request") end
end
if supervisor then
    supervisor.listen(function()
        if phase~="waiting" then return false end
        phase="submitting"
        submit()
        return phase=="watch"
    end)
end
local samples,previousFrame,totalTicks=0,nil,0
local function tick(dt)
    age+=math.clamp(dt,0,0.5)
    if libs.trial and libs.trial.ready then
        totalTicks+=1
        if totalTicks>2400 or age>60 then return finish("trial limit, inspect reservations") end
        if phase=="drain" and (player()~=origin or lifetime(origin)~=originToken) then
            world.suspended=true
            tracker:current()
            return finish("world changed during drain")
        end
    end
    if phase=="check" then
        if not libs.tracked_peds.available(native) or api.resolve("PED::DELETE_PED")~="0x066C9A3A33F10EBF"
            or api.resolve("MISC::GET_FRAME_COUNT")~="0x030EFF3E882056A7" then return finish("unavailable") end
        if libs.trial and libs.trial.ready and not libs.trial.ready() then return finish("preflight refused") end
        origin=player()
        if not origin or not candidate(origin) then return finish("no safe candidate") end
        originToken=lifetime(origin)
        if not originToken then return finish("no reader") end
        if libs.trial and libs.trial.ready then phase="warmup" return end
        phase="request"
    end
    if phase=="warmup" then
        local now=call("MISC::GET_FRAME_COUNT","->i32")
        if totalTicks>300 or not libs.records.integer(now) or (previousFrame and now<previousFrame)
            or player()~=origin or lifetime(origin)~=originToken then return finish("unstable reader") end
        if previousFrame==now then return end
        previousFrame=now
        samples+=1
        if samples<60 then return end
        if not libs.trial.ready() or not candidate(origin) then return finish("preflight lost") end
        log("readers ready, stable player frames=60")
        age,phase=0,"request"
    end
    if phase=="request" then
        if call("STREAMING::IS_MODEL_VALID","u64->b",model)~=true
            or call("STREAMING::IS_MODEL_A_PED","u64->b",model)~=true then return finish("unverified model") end
        call("STREAMING::REQUEST_MODEL","u64->",model)
        held,phase=true,"loading"
    elseif phase=="loading" then
        if age>10 then return finish("model timeout") end
        if call("STREAMING::HAS_MODEL_LOADED","u64->b",model)==true then
            if supervisor then
                phase="waiting"
                log("waiting for owner")
            else submit() end
        end
    elseif phase=="trial" then
        if player()~=origin or lifetime(origin)~=originToken then
            tracker.world.suspended=true
            tracker:current()
            return finish("world changed")
        end
        local ok,reason=pcall(libs.trial.step,tracker,jobs,age,count)
        if ok and not reason then return end
        log("trial end "..tostring(reason).." writes="..tracker.guard.writes)
        if libs.trial.close()==false then return finish("unresolved prop, NPC held") end
        for _,j in ipairs(jobs) do
            if tracker.byTicket[j.ticket] then tracker:cancel(j.ticket) else j.done=true end
        end
        phase="drain"
    elseif phase=="waiting" then
        if age>120 then return finish("owner timeout") end
    elseif phase=="custody" then
        -- This single-world diagnostic has no save-change callback. Abort on
        -- lost player continuity before reading any more tracked results.
        if player()~=origin or lifetime(origin)~=originToken then
            tracker.world.suspended=true
        end
        local entry=tracker.byTicket[keeper.ticket]
        local before=entry and entry.status
        local watching=keeper.phase=="watching"
        local status,detail=keeper:tick(age>=60)
        if watching and keeper.loss then
            log(string.format("loss transition %s -> %s slots=%d requests=%d handles=%d",
                tostring(before),tostring(entry and entry.status),ledger.count,size(tracker.byId),size(tracker.guard.handles)))
        end
        local current=status.." "..tostring(detail)
        if current~=previous then log(current) previous=current end
        if status=="finished" or status=="quarantined" then
            finish(if ledger.count==0 then "drained" else "quarantined")
        end
    elseif phase=="watch" then
        if supervisor.lost() then
            phase="drain"
            local ticket=jobs[1].ticket
            if not tracker.byTicket[ticket] then return finish("terminal before loss") end
            if not tracker:cancel(ticket) then return finish("quarantined") end
        end
    elseif phase=="drain" then
        local active=false
        for i=#jobs,1,-1 do
            local j=jobs[i]
            if j.done then continue end
            local ticket=j.ticket
            tracker:write(ticket,gameplay)
            local entry=tracker.byTicket[ticket]
            local done,why=tracker:drain(ticket)
            tracker:write(ticket,gameplay)
            if why~=j.last then
                local b=ledger.bindings[ticket.memberId]
                log(string.format("id=%d %s token=%s held=%d absent=%d",j.id,tostring(why),
                    tostring(b and b.identity),ledger.count,entry.absent or 0))
                j.last=why
            end
            if done or not tracker.byTicket[ticket] or (entry.status=="quarantined" and not tracker.byId[j.id]) then
                j.done=true
            else active=true end
        end
        if not active then
            if ledger.count==0 and libs.trial and libs.trial.afterDrain then libs.trial.afterDrain() end
            return finish(if ledger.count==0 then "drained" else "quarantined")
        end
    end
end
vise.on_tick(function(dt)
    if phase=="done" then return end
    local ok,err=pcall(tick,dt)
    if not ok then finish("error "..tostring(err)) end
end)
vise.on_unload(function(reason)
    if libs.trial and reason~="shutdown" and not tracker.sealed then libs.trial.close() end
    if reason~="shutdown" then unstream() end
    if ledger.count>0 then log("unresolved at unload="..ledger.count) end
end)
log("armed count="..count)

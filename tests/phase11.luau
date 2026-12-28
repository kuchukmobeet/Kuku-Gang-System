do
local function replay(w,continue)
    local bank=assert(Checkpoint.pack(w.state,"Replay",1))
    local baseline=assert(Checkpoint.unpack(bank,w.state.worldId))
    local copy=World.reopen(baseline)
    continue(w)
    continue(copy)
    equal("same-world",true,Storage.same(w:save(),copy:save()))
end

test("deferred-replay",function()
    local w=fixtureWorld()
    send(w,routine)
    local b=send(w,routine)
    equal("blocked","deferred",b.status)
    replay(w,function(world)
        world:advance(10,true)
        Events.pump(world,2)
        equal("expired","expired",world.state.receipts.request_0043.reason)
        equal("unclaimed",nil,world.state.records.member_3.data.claim)
    end)
end)

test("suspend-replay",function()
    local w=fixtureWorld()
    local id=send(w,abstract("patrol")).instanceId
    w:advance(3,true)
    local other=send(w,abstract("ambush"),{preempt=id,members={"member_1"}}).instanceId
    replay(w,function(world)
        world:advance(5,true)
        assert(world:apply(eventCmd(world,"cancel",other)))
        assert(world:apply(eventCmd(world,"resume",id)))
        world:advance(2,true)
        Events.pump(world,1)
        equal("saved-progress",5000,instance(world,id).elapsedMs)
    end)
end)

test("handoff-replay",function()
    local w=populated()
    assert(startWar(w))
    w:advance(17,true)
    assert(w:apply(operation(w,"return")))
    Conflicts.pump(w,2)
    replay(w,function(world)
        Conflicts.pump(world,2)
        equal("restoring","restoring",war(world).mode)
        equal("cursor",17000,war(world).elapsedMs)
        assert(world:apply(operation(world,"leave")))
    end)
end)

test("third-party",function()
    local w=fixtureWorld()
    local profile=mutable(STANDARD)
    profile.allowOwnershipChange=true
    local id=send(w,abstract("conflict"),{members={"member_1"},
        conflict={id="war",profile=profile,factions={FACTION,"tideworks"}}}).instanceId
    local join=eventCmd(w,"join",id,{faction="ember_lane"})
    assert(w:apply(join))
    reject(w,join,"stale-world")
    w:advance(5,true)
    Conflicts.pump(w,1)
    Events.pump(w,1)
    equal("one-clock",5000,war(w).elapsedMs)
    equal("joined",3,#war(w).factions)
    assert(w:apply(operation(w,"resolve",{areaRevision=2,winner="ember_lane"})))
    equal("single-owner","ember_lane",w.state.owners[AREA])
    equal("unclaimed",nil,w.state.records.member_1.data.claim)
    reject(w,operation(w,"resolve",{areaRevision=2,winner="tideworks"}),"already-resolved")
    Events.validate(w.state)
end)

test("overlap-owner",function()
    local w=fixtureWorld()
    local other=site(function(d) d.id="other" end)
    assert(w:apply(Territories.command(w.state,other)))
    local id=send(w,routine).instanceId
    local runtime=Territories.new(2)
    local candidates={[AREA]=Members.report(w.state,AREA).roster,other=roster("a",6)}
    local tickets=runtime:step(w.state,COURTYARD.boundary.center,candidates,2)
    equal("capacity",2,#tickets)
    equal("not-present",nil,runtime.ledger.bindings.member_1)
    assert(w:apply(order(w,"transfer",{owner="tideworks"})))
    equal("retained",id,w.state.records.member_1.data.claim)
    equal("no-new-roster",0,#Members.report(w.state,AREA).roster)
    local b=send(w,abstract("patrol"),{members={"member_1"}})
    equal("stale-owner","stale-territory",b.reason)
    equal("exclusive",id,w.state.records.member_1.data.claim)
    assert(w:apply(eventCmd(w,"cancel",id)))
    equal("free",nil,w.state.records.member_1.data.claim)
end)

test("route-invalid",function()
    local w=fixtureWorld()
    local siteData=mutable(w.state.records[AREA].data)
    siteData.routes={{id="route",style="reverse",points={{position={120,-440,14}},{position={121,-440,14}}}}}
    siteData.roaming.mode,siteData.roaming.routeId="route","route"
    assert(w:apply(Territories.command(w.state,siteData)))
    local id=send(w,abstract("patrol")).instanceId
    local ambush=send(w,abstract("ambush"),{preempt=id,members={"member_1"}}).instanceId
    local edited=mutable(w.state.records[AREA].data)
    edited.routes,edited.roaming.mode,edited.roaming.routeId={},"bounded_wander",nil
    assert(w:apply(Territories.command(w.state,edited)))
    assert(w:apply(eventCmd(w,"cancel",ambush)))
    reject(w,eventCmd(w,"resume",id),"resume-invalid")
    assert(w:apply(eventCmd(w,"cancel",id)))
    equal("released",nil,w.state.records.member_1.data.claim)
    equal("fallback","bounded_wander",w.state.records[AREA].data.roaming.mode)
end)

test("scale-limit",function()
    local w=fixtureWorld()
    local def=abstract("patrol")
    for i=1,2 do equal("accepted","accepted",send(w,def).status) end
    local bank,size=Checkpoint.pack(w.state,"Scale",1)
    assert(bank,size)
    local count=0
    for i=1,10 do
        local faction=mutable(HARBOR)
        faction.id="extra_"..i
        local extra=site(function(d) d.id="new_area_"..i d.factionId=faction.id end)
        assert(save(w,faction))
        assert(w:apply(Territories.command(w.state,extra)))
        local nextBank,measure=Checkpoint.pack(w.state,"Scale",1)
        if not nextBank then
            equal("first-limit","node-limit",measure)
            vise.log("SCALE "..count.." "..size.nodes.." "..size.bytes)
            break
        end
        size=measure
        count+=1
    end
    equal("bounded",true,count<10)
end)
end

do
    local function invalid(change)
        local w=configured()
        Decisions.pump(w,1)
        Events.pump(w,1)
        local state=mutable(w:save())
        change(state)
        local bank=assert(Checkpoint.pack(state,"Bad",1))
        local result,reason=Checkpoint.unpack(bank,state.worldId)
        equal("no-load",nil,result)
        equal("detected","invalid-state",reason)
    end
    test("corrupt-active",function()
        invalid(function(s) s.eventClaims.instances.event_0042.graph.components.finish.revision=99 end)
        invalid(function(s) s.eventClaims.instances.event_0042.graph.components.finish.capability="missing" end)
    end)
    test("corrupt-policy",function()
        invalid(function(s) s.pendingDecisions[FACTION].catalog={} end)
        invalid(function(s) s.receipts.request_0042=nil end)
    end)
end

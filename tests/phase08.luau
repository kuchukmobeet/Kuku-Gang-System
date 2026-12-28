local Decisions=require("@/decisions")
local function decision(w,op,options,id)
    return Decisions.command(w.state,id or FACTION,op,options)
end
local function config(w,p,id)
    return w:apply(decision(w,"configure",{policy=p or POLICY,catalog={routine_activity=routine}},id))
end
local function observe(w,value,id,key,expiry)
    local now=w.state.clock.worldTimeMs
    return w:apply(decision(w,"observe",{observations={[key or "scheduleFit"]={
        value=value,source="schedule",at=now,expires=expiry or now+50000,confidence=1}}},id))
end
local function policyState(w,id) return w.state.pendingDecisions[id or FACTION] end
local function configured()
    local w=fixtureWorld()
    assert(config(w))
    assert(observe(w,0.8))
    local state=table.clone(w:save())
    state.worldRevision=17
    return World.reopen(table.freeze(state))
end

test("utility",function()
    local options={{key="b",score=.62},{key="a",score=.70},{key="c",score=.59}}
    local draws=0
    local function draw() draws+=1 return .60 end
    equal("shortlist","b",Decisions.choose(options,POLICY,nil,0,draw).key)
    equal("switch",nil,Decisions.choose(options,POLICY,{score=.58,sinceMs=0},30000,draw))
    equal("hold",nil,Decisions.choose(options,POLICY,{score=.1,sinceMs=0},29999,draw))
    equal("singleton","a",Decisions.choose({options[2]},POLICY,nil,0,draw).key)
    local p=mutable(POLICY)
    p.variation.enabled=false
    options[1].score=.7
    equal("tie","a",Decisions.choose(options,p,nil,0,draw).key)
    equal("wait",nil,Decisions.choose({},p,nil,0,draw))
    equal("one-draw",1,draws)
    equal("smooth",.15625,Decisions.curve({curve="smooth"},.25))
    equal("threshold",1,Decisions.curve({curve="threshold",threshold=.5},.5))
    local factor={input="x",curve="linear",weight=0}
    equal("zero",nil,Decisions.score({factor},{x=1}))
    factor.weight=math.huge
    equal("nonfinite",nil,Decisions.score({factor},{x=1}))
    factor.weight,factor.curve=1,nil
    equal("missing",nil,Decisions.score({factor},{x=1}))
end)

test("knowledge",function()
    local w=configured()
    local _,trace=Decisions.evaluate(w.state,FACTION,policyState(w))
    equal("age",0,trace.freshness.scheduleFit.ageMs)
    local draft=decision(w,"evaluate")
    w:advance(50,true)
    reject(w,draft,"stale-time")
    local _,expired=Decisions.evaluate(w.state,FACTION,policyState(w))
    equal("expiry",false,expired.freshness.scheduleFit.known)
    equal("soft",.666667,expired.score)
    equal("mandatory",nil,Decisions.score(POLICY.decisionTypes[1].considerations,{scheduleFit=1}))
    local state=mutable(w:save())
    state.eventClaims.seats[AREA.."/conversation_corner/2"]="other"
    local _,blocked=Decisions.evaluate(state,FACTION,policyState(w))
    equal("seat-gate","seats",blocked.options[1].reason)
    equal("no-change","wait",blocked.choice)
    local stale=decision(w,"evaluate")
    assert(observe(w,.95))
    reject(w,stale,"stale-world")
    equal("bad-confidence",false,observe(w,1.1))
end)

local decisionBank
test("policy-harbor",function()
    local w=configured()
    local before=w.state.streams
    local rng=policyState(w).selection
    equal("evaluated",1,Decisions.pump(w,1))
    local d=policyState(w)
    equal("score",.866667,d.trace.score)
    equal("input",17,d.trace.revision)
    equal("request","request_0042",d.pending)
    equal("selection",rng.state,d.selection.state)
    equal("isolation",normalize(before),normalize(w.state.streams))
    equal("reserved",1,Events.pump(w,1))
    equal("seat-count",2,#instance(w).seats)
    equal("accepted","accepted",policyState(w).status)
    assert(w:apply(decision(w,"evaluate")))
    equal("dedup",42,w.state.counters.request)
    equal("reason","committed",policyState(w).trace.options[1].reason)
    decisionBank=assert(Checkpoint.pack(w.state,"Active",1))
end)

local function completePolicy(w)
    w:advance(30,true)
    Events.pump(w,1)
    Events.pump(w,1)
    local d=policyState(w)
    equal("completion",150000,d.history.at)
    equal("cooldown",170000,d.cooldowns[d.history.key])
    w:advance(19.999,true)
    assert(w:apply(decision(w,"evaluate")))
    equal("still-cooling","cooldown",policyState(w).trace.options[1].reason)
    w:advance(.001,true)
    assert(observe(w,.8))
    equal("fresh",1,Decisions.pump(w,1))
    equal("eligible",.866667,policyState(w).trace.score)
    return normalize(policyState(w).trace)
end
test("policy-finish",function()
    local a=World.reopen(assert(Checkpoint.unpack(decisionBank,"world_harbor")))
    local b=World.reopen(assert(Checkpoint.unpack(decisionBank,"world_harbor")))
    equal("replay",completePolicy(a),completePolicy(b))
end)

test("feedback",function()
    local w=configured()
    Decisions.pump(w,1)
    local rng=policyState(w).selection
    local r=proposed(w,routine,{priority=5})
    assert(Events.submit(w,r,routine))
    Events.pump(w,2)
    equal("deferred","deferred",policyState(w).status)
    w:advance(10,true)
    equal("pending",0,Decisions.pump(w,1))
    Events.pump(w,1)
    equal("backoff",140000,policyState(w).retry)
    equal("no-draw",rng.state,policyState(w).selection.state)
    reject(w,decision(w,"evaluate"),"backoff")
end)

test("preferences",function()
    local w=fixtureWorld()
    local a,b=mutable(POLICY),mutable(POLICY)
    a.decisionTypes[1].considerations={{input="threat",curve="linear",weight=1}}
    b.decisionTypes[1].considerations={{input="threat",curve="threshold",threshold=.8,weight=1}}
    assert(config(w,a))
    assert(config(w,b,"tideworks"))
    equal("stagger",250,policyState(w,"tideworks").due-policyState(w).due)
    local function score(id,threat)
        assert(observe(w,threat,id,"threat"))
        local d=policyState(w,id)
        local view=Decisions.snapshot(w.state,id,d)
        return Decisions.score(d.policy.decisionTypes[1].considerations,view.inputs)
    end
    equal("linear",.6,score(FACTION,.6))
    equal("threshold",0,score("tideworks",.6))
    equal("observed-change",1,score("tideworks",.9))
    equal("coalesced",1,Decisions.pump(w,1))
    w:advance(1,true)
    equal("later",1,Decisions.pump(w,1))
    equal("age",1000,policyState(w,"tideworks").maxAgeMs)
end)

test("rotation",function()
    local w=configured()
    local state=mutable(w:save())
    state.owners.zz=FACTION
    state.records.zz=state.records[AREA]
    local d=state.pendingDecisions[FACTION]
    d.policy.maxCandidates=1
    local _,first,cursor=Decisions.evaluate(state,FACTION,d)
    d.cursor=cursor
    local _,second=Decisions.evaluate(state,FACTION,d)
    equal("cap",1,#first.options)
    equal("rotated",false,first.options[1].key==second.options[1].key)
    equal("wait","wait",second.choice)
end)

test("autonomous",function()
    local w=configured()
    for _=1,20 do
        Decisions.pump(w,1)
        Events.pump(w,2)
        Events.pump(w,2)
        Events.validate(w.state)
        for id,c in pairs(w.state.commitments) do
            equal("instance",id,w.state.receipts[c.requestId].instanceId)
            equal("receipt","accepted",w.state.receipts[c.requestId].status)
        end
        w:advance(10,true)
    end
    equal("several",true,w.state.counters.request>=44)
    equal("bounded",true,w.state.counters.request-w.state.counters.retiredRequest<=1)
end)

test("choice-reload",function()
    local w=fixtureWorld()
    local p=mutable(POLICY)
    p.decisionTypes[2]=mutable(p.decisionTypes[1])
    p.decisionTypes[2].id="alternate"
    assert(config(w,p))
    local bank=assert(Checkpoint.pack(w.state,"Multi",1))
    local resumed=World.reopen(assert(Checkpoint.unpack(bank,"world_harbor")))
    local before=policyState(w).selection.state
    for _,world in ipairs({w,resumed}) do
        assert(Decisions.pump(world,1)==1)
        local d=policyState(world)
        equal("draw",true,d.trace.draw~=nil and before~=d.selection.state)
    end
    equal("persisted",normalize(policyState(w)),normalize(policyState(resumed)))
    local other=configured()
    assert(startWar(other,false,STANDARD,"war",AREA,{"member_1","member_2","member_3","member_4","member_5"}))
    local _,trace=Decisions.evaluate(other.state,FACTION,policyState(other))
    equal("conflict-exclusion","members",trace.options[1].reason)
end)

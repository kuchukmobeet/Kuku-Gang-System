local Events = require("@/events")
local Graph = require("@/graph")
local routine = ROUTINE.definition
local function fixtureWorld()
    local state = table.clone(populated():save())
    state.worldId, state.worldRevision = "world_harbor",17
    local counters = table.clone(state.counters)
    counters.request, counters.retiredRequest = 41,41
    state.counters = table.freeze(counters)
    local w = World.reopen(table.freeze(state))
    w:advance(120,true)
    return w
end

local function abstract(id)
    local def = mutable(routine)
    def.id, def.parameters = id, {"factionId","territoryId"}
    return def
end
local function proposed(w, def, options)
    local p = {territoryId = AREA, factionId = FACTION}
    if def.id == routine.id then p.spotId = "conversation_corner" end
    return Events.request(w.state, def, p, options)
end
local function send(w,def,options)
    local r = proposed(w,def,options)
    assert(Events.submit(w,r,def))
    local _, issue = Events.pump(w,1)
    assert(not issue, issue)
    return w.state.receipts[r.requestId]
end
local function eventCmd(w,op,id,opts)
    return Events.command(w.state,op,id,opts)
end
local function instance(w,id)
    return w.state.eventClaims.instances[id or "event_0042"]
end

test("builder",function()
    local p = ROUTINE.request.parameters
    local def = mutable(routine)
    local graph = assert(Graph.build(def,p,{},"offscreen"))
    equal("pinned", 1, graph.components.activity.revision)
    equal("completed-step", nil, Graph.replace(graph,2,def.components[1]))
    equal("unstarted", true, Graph.replace(graph,2,def.components[3]) ~= nil)
    equal("parameters", nil, Graph.build(def,{},{},"offscreen"))
    equal("mode", nil, Graph.build(def,p,{},"live"))
    def.components[1].input = "number"
    equal("contract", nil, Graph.build(def,p,{},"offscreen"))
    def.components[1].input, def.components[1].role = nil,"driver"
    equal("role", nil, Graph.build(def,p,{},"offscreen"))
    def.components[1].role, def.components[1].capability = nil,"unsupported"
    equal("capability", nil, Graph.build(def,p,{},"offscreen"))
    def.components[1].capability = nil
    def.sequence[3] = "reserve"
    equal("cycle", nil, Graph.build(def,p,{},"offscreen"))
    local parallel = {id="both",type="parallel",revision=1,branches={"validate","reserve"},join="all"}
    table.insert(def.components,parallel)
    def.sequence = {"both","activity","finish"}
    def.components[3].when = "enabled"
    local branched = assert(Graph.build(def,p,{},"offscreen"))
    equal("optional-skipped", 2, #branched.steps)
    equal("waiting", false, Graph.join(parallel,{reserve=true}))
    equal("joined", true, Graph.join(parallel,{reserve=true,validate=true}))
    parallel.join = "any"
    equal("first", true, Graph.join(parallel,{reserve=true}))
end)

local eventBank
test("admit-pair",function()
    local w = fixtureWorld()
    w:subscribe(function() error("notification lost") end)
    local r = ROUTINE.request
    assert(Events.submit(w,r,routine))
    equal("admitted",1,Events.pump(w,1))
    local e = instance(w)
    equal("receipt","accepted",w.state.receipts.request_0042.status)
    equal("members",2,#e.members)
    equal("seat-one",AREA .. "/conversation_corner/1",e.seats[1])
    equal("seat-two",AREA .. "/conversation_corner/2",e.seats[2])
    equal("claim",e.id,w.state.records.member_1.data.claim)
    equal("commitment",e.requestId,w.state.commitments[e.id].requestId)
    local before = w.state
    equal("duplicate",e.id,Events.submit(w,r,routine).instanceId)
    equal("untouched",true,before == w.state)
    local altered = mutable(r)
    altered.priority = 10
    equal("conflict",nil,Events.submit(w,altered,routine))
    local competition = send(w,routine,{members={"member_3","member_4"}})
    equal("deferred","deferred",competition.status)
    equal("reason","seat-busy",competition.reason)
    equal("no-partial",nil,w.state.records.member_3.data.claim)
    equal("no-instance",nil,instance(w,"event_0043"))
    w:advance(10,true)
    Events.pump(w,2)
    equal("exact-deadline","expired",w.state.receipts.request_0043.reason)
    w:advance(5,true)
    Events.pump(w,2)
    equal("midpoint",15000,instance(w).elapsedMs)
    eventBank = assert(Checkpoint.pack(w.state,"Events",1))
end)

test("finish-pair",function()
    local w = World.reopen(assert(Checkpoint.unpack(eventBank, "world_harbor")))
    local r = ROUTINE.request
    equal("reload-duplicate","event_0042",Events.submit(w,r,routine).instanceId)
    assert(w:apply(eventCmd(w,"compact","prefix",{through=43})))
    equal("gap",41,w.state.counters.retiredRequest)
    w:advance(15,true)
    Events.pump(w,2)
    equal("completing","completing",instance(w).state)
    Events.pump(w,2)
    equal("finish",150000,instance(w).finishedMs)
    equal("done","completed",instance(w).state)
    equal("released",nil,next(w.state.eventClaims.seats))
    equal("members-free",nil,w.state.records.member_1.data.claim)
    equal("effect",true,w.state.eventClaims.effects["event_0042/finish/1/1"])
    equal("no-reapply",0,Events.pump(w,2))
    assert(w:apply(eventCmd(w,"compact","prefix",{through=43})))
    equal("prefix",43,w.state.counters.retiredRequest)
    local _, reason = Events.submit(w,r,routine)
    equal("retired","retired-request",reason)
end)

test("preemption",function()
    local w = fixtureWorld()
    local patrol = send(w,abstract("patrol"),{members={"member_1"}}).instanceId
    local attack = send(w,abstract("interruption"),{members={"member_1"},preempt=patrol}).instanceId
    equal("suspended","suspended",instance(w,patrol).state)
    equal("transferred",attack,w.state.records.member_1.data.claim)
    reject(w,eventCmd(w,"resume",patrol),"busy-member")
    assert(w:apply(eventCmd(w,"cancel",attack)))
    assert(w:apply(eventCmd(w,"resume",patrol)))
    equal("reclaimed",patrol,w.state.records.member_1.data.claim)
    local protected = abstract("vehicle_encounter")
    protected.interruptionPolicy = "protected"
    local vehicle = send(w,protected,{members={"member_2"}}).instanceId
    local blocked = send(w,abstract("interruption"),{members={"member_2"},preempt=vehicle})
    equal("protected","protected-event",blocked.reason)
    equal("still-reserved",vehicle,w.state.records.member_2.data.claim)
end)

test("linked",function()
    local w = fixtureWorld()
    local event = send(w,abstract("territory_conflict"),{members={"member_1"},
        conflict={id="war",factions={FACTION,"tideworks"},profile=STANDARD}}).instanceId
    equal("link",event,war(w).eventId)
    assert(w:apply(eventCmd(w,"join",event,{faction="ember_lane"})))
    equal("third",3,#war(w).factions)
    reject(w,eventCmd(w,"join",event,{faction="ember_lane"}),"invalid-join")
    w:advance(5,true)
    equal("single-clock",0,Events.pump(w,2))
    Conflicts.pump(w,1)
    equal("war-clock",5000,war(w).elapsedMs)
    local before = w.state.worldRevision
    assert(w:apply(operation(w,"resolve",{areaRevision=2})))
    equal("one-commit",before+1,w.state.worldRevision)
    equal("terminal","completed",instance(w,event).state)
    equal("released",nil,w.state.records.member_1.data.claim)
    equal("no-commitment",nil,w.state.commitments[event])
    reject(w,eventCmd(w,"join",event,{faction="ember_lane"}),"terminal-or-missing")
end)

test("children",function()
    local w = fixtureWorld()
    local def = abstract("patrol")
    local parent = send(w,def).instanceId
    local a = send(w,def,{parent=parent}).instanceId
    local b = send(w,def,{parent=parent,cancelWithParent=false}).instanceId
    local c = send(w,def,{parent=a}).instanceId
    equal("max-depth","child-limit",send(w,def,{parent=c}).reason)
    assert(w:apply(eventCmd(w,"cancel",parent)))
    equal("cancel-child","cancelled",instance(w,a).state)
    equal("cancel-grandchild","cancelled",instance(w,c).state)
    equal("independent","running",instance(w,b).state)
    equal("still-owned",b,w.state.records.member_3.data.claim)
end)

test("queue-order",function()
    local w = fixtureWorld()
    local def = abstract("recovery")
    for _, n in ipairs({0,4,4}) do assert(Events.submit(w,proposed(w,def,{priority=n}),def)) end
    equal("bounded",1,Events.pump(w,1))
    equal("priority","accepted",w.state.receipts.request_0043.status)
    equal("later","queued",w.state.receipts.request_0044.status)
    equal("low","queued",w.state.receipts.request_0042.status)
    assert(w:apply(Territories.command(w.state,w.state.records[AREA].data)))
    Events.pump(w,1)
    equal("stale","stale-territory",w.state.receipts.request_0044.reason)
end)

test("failure-retry",function()
    local w = fixtureWorld()
    local bad = abstract("recovery")
    bad.components[2].revision = 999
    local r = proposed(w,bad)
    equal("unavailable",nil,Events.submit(w,r,bad))
    equal("unchanged",41,w.state.counters.request)
    local def = abstract("recovery")
    local startup = send(w,def,{starting=true}).instanceId
    local wait = send(w,def,{members={"member_1"}})
    equal("wait","deferred",wait.status)
    equal("no-spin",0,Events.pump(w,2))
    w:advance(5,true)
    Events.pump(w,2)
    equal("timeout","startup-timeout",instance(w,startup).reason)
    w:advance(1,true)
    Events.pump(w,1)
    equal("resumed","accepted",w.state.receipts[wait.request.requestId].status)
    local event = "event_0043"
    local stale = eventCmd(w,"progress",event)
    stale.generation = 0
    reject(w,stale,"stale-generation")
end)

test("final-seat",function()
    local w = fixtureWorld()
    local edited = mutable(w.state.records[AREA].data)
    for _,spot in ipairs(edited.activitySpots) do
        if spot.id == "conversation_corner" then spot.type, spot.requiresPartner = "rest",false end
    end
    assert(w:apply(Territories.command(w.state,edited)))
    local a = send(w,routine,{members={"member_1"},seatOrder={2}})
    equal("second-only","accepted",a.status)
    local b = send(w,routine,{members={"member_3","member_4"}})
    equal("last-seat","seat-busy",b.reason)
    equal("no-leak",nil,w.state.eventClaims.seats[AREA .. "/conversation_corner/1"])
    equal("member-free",nil,w.state.records.member_4.data.claim)
    equal("no-commitment",nil,w.state.commitments.event_0043)
end)

test("physical-confirm",function()
    local w = fixtureWorld()
    local id = send(w,routine,{physical=true}).instanceId
    w:advance(30,true)
    Events.pump(w,1)
    Events.pump(w,1)
    local key = id .. "/finish/1/1"
    equal("pending","unconfirmed",w.state.eventClaims.physical[key])
    assert(w:apply(eventCmd(w,"compact","prefix",{through=42})))
    equal("kept",41,w.state.counters.retiredRequest)
    reject(w,eventCmd(w,"confirm-effect",key),"unconfirmed-effect")
    assert(w:apply(eventCmd(w,"confirm-effect",key,{confirmed=true})))
    equal("cleared",nil,w.state.eventClaims.physical[key])
    equal("durable",true,w.state.eventClaims.effects[key])
end)

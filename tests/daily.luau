local Daily=require("@/daily")
local Territories=require("@/territories")
return function(test,equal,fixture,aligned,route,windows,mutable,startWar)
local function setup(change,count)
    local r,h,t,u,n=fixture(change,count,true)
    local w=r.field.tracker.world
    local d=Daily.new(r,42)
    h.input={playing=true,position=r.def.boundary.center,minute=0,movement=true,activities={}}
    function h.run(seconds,budget)
        w:advance(seconds,true)
        return d:tick(h.input,budget or 2)
    end
    return d,h,t,u,w,n
end

test("daily-patrol",function()
    local d,h,t,u,w=setup(windows,2)
    local first=h.run(0,1)
    equal("one",1,first.jobs)
    equal("fixed","fixed-composition",first.profile)
    equal("target",6,first.target)
    equal("first-ticket",true,h[t].task~=false)
    equal("no-duplicate",0,h.run(0).jobs)
    equal("second-turn",1,h.run(0.1,1).jobs)
    equal("both",2,h.tasks)
    equal("other-ticket",true,h[u].task~=false)
    h.input.playing=false
    equal("paused",0,h.run(0.1).jobs)
    h.input.playing=true
    equal("active",2,h.run(0.1).jobs)
    equal("no-reissue",2,h.tasks)
    assert(startWar(w,true))
    equal("yield-to-conflict",2,h.run(0.1,0).cancelled)
    equal("both-cleared",2,h.stops)
    equal("reserved",0,h.run(1).jobs)
    equal("empty",nil,next(d.r.busy))
end)

test("daily-social",function()
    local d,h,t,u=setup(aligned,2)
    h.input.activities.conversation=true
    equal("one-pair",1,h.run(0).jobs)
    equal("one-job",d.r.busy[t],d.r.busy[u])
    equal("two-approaches",2,h.tasks)
    for _,ticket in ipairs({t,u}) do h[ticket].position=h[ticket].task.position end
    equal("only-advance-once",1,h.run(0.1).jobs)
    equal("no-align-yet",2,h.tasks)
    h.run(0.1)
    for _,ticket in ipairs({t,u}) do
        local sample=h[ticket]
        sample.position=sample.task.position
        sample.facing,sample.facingTask=true,sample.task
    end
    h.run(0.1)
    equal("ready","perform",d.r.busy[t].phase)
    h[u].position={117,-440,14}
    h.run(0.1)
    equal("no-partial-performance",4,h.tasks)
    equal("released",nil,next(d.r.seats.occupied))
    equal("no-storm",0,h.run(1).jobs)
    h.run(4)
    equal("cooldown-roam","move",h[t].task.phase)
    h[t].task="combat"
    h.run(0.1)
    equal("combat-preserved","combat",h[t].task)
    equal("other-still-patrolling",true,d.r.busy[u]~=nil)
end)

local function benches(d)
    aligned(d)
    local spot=d.activitySpots[1]
    spot.type,spot.requiresPartner,spot.objectId,spot.fallback="rest",false,"bench","solo"
    d.objects={{id="bench",kind="existing",expectedType="seat",position=spot.position}}
    local other=mutable(spot)
    other.id,other.objectId,other.type="watch_corner",nil,"watch"
    other.slots[1].position={122,-441,14}
    d.activitySpots[2]=other
end

-- Authored test data only. These names and transforms do not describe GTA.
local function chair(def)
    benches(def)
    local spot=def.activitySpots[1]
    spot.capacity,spot.slots[2],spot.durationSeconds=1,nil,{4,4}
    def.objects[1].fixture={model="test_chair",scenario="test_sit",headingRadians=0}
end

local function trial(count)
    local d,h,t,u,w=setup(chair,count or 1)
    local raw={objectId="bench",model="test_chair",kind="seat",headingRadians=math.pi*2,
        scenario="test_sit",point="point1",identity="chair1",position={125,-440,14},
        pointPosition={124,-440,14},frame=0,epoch=w.physicalEpoch,occupant=false,
        fresh=true,existing=true,unique=true,active=true}
    assert(raw.epoch)
    h.input.movement=false
    h.input.activities={rest=true}
    h.input.objects={bench=raw}
    h.uses=0
    function h.fixture(ticket,id)
        assert(ticket==t and id=="bench")
        return h.dispatch or raw
    end
    function h.useFixture(ticket,handle,task)
        assert(ticket==t and task.phase=="perform" and task.fixture.identity=="chair1")
        assert(task.fixture.point=="point1" and task.fixture.scenario=="test_sit")
        assert(not task.fixture.handle and table.isfrozen(task.fixture))
        h.uses+=1
        return h.task(ticket,handle,task)
    end
    function h.tick(seconds,budget)
        raw.frame+=1
        if h[t].interaction then h[t].interaction.frame=raw.frame end
        return h.run(seconds or 0.1,budget)
    end
    function h.approach()
        h.tick()
        local job=assert(d.r.busy[t])
        h[t].position=h[t].task.position
        h.tick()
        h.tick()
        h[t].position=h[t].task.position
        h[t].facing,h[t].facingTask=true,h[t].task
        h.tick()
        equal("aligned","perform",job.phase)
        return job
    end
    function h.seated()
        local job=h.approach()
        h.tick()
        equal("dedicated-task",1,h.uses)
        h.tick(2)
        equal("no-use-yet",nil,job.untilMs)
        raw.occupant=t
        h.tick(1)
        equal("occupancy-alone",nil,job.untilMs)
        h[t].interaction={task=h[t].task,identity="chair1",point="point1",scenario="test_sit"}
        h.tick()
        equal("confirmed-duration",4000,job.untilMs-d.r.now)
        return job
    end
    return d,h,t,raw,u
end

test("fixture-evidence",function()
    local d,h,t,raw=trial()
    local seats=d.r.seats
    local function probe(s)
        raw.frame+=1
        if type(s)=="table" then s.frame=raw.frame end
        equal("not-available",false,seats:observe("bench",s,raw.epoch))
        equal("not-claimed",nil,seats:reserve("conversation_corner",1))
    end
    probe("seat")
    for key,bad in pairs({identity="",point="",model="copy",kind="table",scenario="other",
        objectId="elsewhere",existing=false,unique=false,active=false,fresh=false,epoch={},
        position={125,-440,15},headingRadians=0.1,occupant=t}) do
        local copy=table.clone(raw)
        copy[key]=bad
        probe(copy)
    end
    local unknown=table.clone(raw)
    unknown.occupant=nil
    probe(unknown)
    raw.pointPosition={125,-440,14}
    equal("wrong-point",0,h.tick().jobs)
    raw.pointPosition={124,-440,14}
    equal("one-job",1,h.tick().jobs)
    equal("stale",1,h.run(0.1,0).cancelled)
    equal("released",nil,next(seats.occupied))
    equal("no-use",0,h.uses)
end)

test("fixture-fallback",function()
    local d,h,t,raw=trial()
    local job=h.seated()
    h.input.objects={}
    h.input.activities.watch=true
    equal("withdraw",1,h.tick(0.1,0).cancelled)
    equal("ended","cancelled",job.done)
    equal("free",nil,next(d.r.seats.occupied))
    equal("no-users",nil,next(d.r.seats.users))
    equal("no-changes","chair1",raw.identity)
    equal("stopped",h.tasks,h.stops)
    equal("one-use",1,h.uses)
    equal("next",1,h.tick().jobs)
    equal("solo","watch",d.r.busy[t].spot.type)
    equal("independent",nil,d.r.busy[t].claim.objectId)
end)

test("fixture-completed",function()
    local d,h,t=trial()
    local job=h.seated()
    h.tick(3.999)
    equal("held",job,d.r.busy[t])
    h.tick(.002)
    equal("finished","complete",job.done)
    equal("released",nil,next(d.r.seats.occupied))
    equal("one-use",1,h.uses)
    equal("balanced",h.tasks,h.stops)
end)

test("fixture-checkpoint",function()
    local d,h=trial()
    h.seated()
    local Checkpoint=require("@/checkpoint")
    local w=d.r.field.tracker.world
    local bank=assert(Checkpoint.pack(w.state,"Seat",1))
    local restored=assert(Checkpoint.unpack(bank,w.state.worldId))
    local def=restored.records[d.r.def.id].data
    local f=def.objects[1].fixture
    equal("authored","test_chair",f.model)
    equal("scenario","test_sit",f.scenario)
    equal("no-runtime-id",nil,f.identity)
    local fresh=require("@/activities").new(def)
    equal("no-occupancy",nil,next(fresh.claims))
    equal("new-proof-required",nil,fresh:reserve("conversation_corner",1))
end)

test("fixture-late",function()
    local d,h,t=trial()
    local job=h.approach()
    h.tick()
    h.tick(8)
    equal("timeout","solo",job.done)
    equal("released",nil,next(d.r.seats.occupied))
    equal("no-reissue",1,h.uses)
    equal("fallback",true,d.solo[t])
    equal("balanced",h.tasks,h.stops)
end)

test("fixture-race",function()
    local d,h,t,raw=trial()
    local job=h.approach()
    h.dispatch=table.clone(raw)
    h.dispatch.frame+=1
    h.dispatch.occupant={}
    h.tick()
    equal("stolen","solo",job.done)
    equal("no-use",0,h.uses)
    equal("no-claim",nil,next(d.r.seats.claims))
end)

for _,mode in ipairs({"replacement","foreign","readback"}) do
    test("fixture-"..mode,function()
        local d,h,t,raw=trial()
        local job=h.seated()
        if mode=="replacement" then raw.identity="chair2"
        elseif mode=="foreign" then h[t].task="combat" raw.occupant={}
        else h[t].interaction.point="other" end
        h.tick()
        equal("aborted",true,job.done~=nil and job.done~="complete")
        equal("eligible",true,d.solo[t])
        equal("released",nil,next(d.r.seats.occupied))
        equal("unchanged",if mode=="foreign" then "combat" else false,h[t].task)
        equal("no-repeat",1,h.uses)
    end)
end

test("fixture-duplicate",function()
    local d,h,t,raw,u=trial(2)
    equal("only-one",1,h.tick().jobs)
    equal("second-free",nil,d.r.busy[u])
    equal("reserved",false,d.r:available("conversation_corner",1))
    raw.point="point2"
    equal("displaced",1,h.tick(0.1,0).cancelled)
    equal("no-use",0,h.uses)
end)

test("fixture-vacated",function()
    local d,h,t,raw=trial()
    h.seated()
    raw.occupant=false
    equal("cancel-free-of-budget",1,h.tick(0.1,0).cancelled)
    equal("released",nil,next(d.r.seats.occupied))
    equal("fallback",true,d.solo[t])
    equal("confirmed-stop",false,h[t].task)
end)

test("fixture-no-adapter",function()
    local d,h,t=trial()
    local job=h.approach()
    h.useFixture=nil
    h.tick()
    equal("unsupported","refused",job.done)
    equal("no-generic-task",2,h.tasks)
    equal("no-current-task",false,h[t].task)
    equal("released",nil,next(d.r.seats.occupied))
end)

test("fixture-alias",function()
    local d,h,t,raw=trial()
    local seats=d.r.seats
    local alias=mutable(seats.objects.bench)
    alias.id="second"
    seats.objects.second=alias
    local spot=mutable(seats.spots.conversation_corner)
    spot.id,spot.objectId="another","second"
    seats.spots.another=spot
    local copy=table.clone(raw)
    copy.objectId="second"
    assert(seats:observe("bench",raw,raw.epoch))
    assert(seats:observe("second",copy,raw.epoch))
    local first=assert(seats:reserve("conversation_corner",1))
    equal("same-object",nil,seats:reserve("another",1))
    copy.identity,copy.frame="other",1
    assert(seats:observe("second",copy,raw.epoch))
    equal("same-point",nil,seats:reserve("another",1))
    assert(seats:release(first))
    equal("new-observation-required",nil,seats:reserve("another",1))
    equal("no-leaks",nil,next(seats.occupied))
end)

test("fixture-solo",function()
    local d,h,t,raw=trial()
    h.seated()
    h.input.objects={}
    h.tick()
    equal("solo",true,d.solo[t])
    h.input.objects={bench=raw}
    raw.occupant=false
    equal("no-object-retry",0,h.tick(31).jobs)
    h.input.activities.watch=true
    equal("available",1,h.tick().jobs)
    equal("independent","watch",d.r.busy[t].spot.type)
end)

test("daily-fallback",function()
    local d,h,t=setup(benches,1)
    h.input.activities={rest=true}
    h.input.objects={bench="seat"}
    equal("selected",1,h.run(0).jobs)
    equal("bench","bench",d.r.busy[t].claim.objectId)
    h.input.objects={}
    h.input.activities.watch=true
    equal("lost",1,h.run(0.1,0).cancelled)
    equal("released",nil,next(d.r.seats.claims))
    equal("fallback-requested",true,d.solo[t])
    h.run(0.1)
    equal("alternative","watch",d.r.busy[t].spot.type)
    equal("without-object",nil,d.r.busy[t].claim.objectId)
    equal("consumed",nil,d.solo[t])
    h.input.activities={}
    equal("support-lost",1,h.run(0.1).cancelled)
    equal("one-stop-each",2,h.stops)
    h.input.movement=false
    equal("unsupported",0,h.run(0.1).jobs)
end)

test("daily-opportunity",function()
    local d,h,t=setup(benches,1)
    h.input.activities.rest=true
    h.run(0)
    equal("walking","move",h[t].task.phase)
    h.input.objects={bench="seat"}
    h[t].position=h[t].task.position
    h.run(0.1)
    local delay=d.r.busy[t].untilMs-d.r.now
    h.run((delay-1)/1000)
    equal("wait","dwell",d.r.busy[t].phase)
    h.run(0.002)
    equal("done",nil,d.r.busy[t])
    h.run(0.1)
    equal("new-opportunity","bench",d.r.busy[t].claim.objectId)
    equal("only-two",2,h.tasks)
end)

test("daily-shutdown",function()
    local d,h,t,u,w=setup(aligned,2)
    h.input.activities.conversation=true
    h.run(0)
    h.input.position={300,-440,14}
    equal("grace","grace",h.run(0.1).status)
    equal("retire","retire",h.run(10).status)
    equal("release",nil,next(d.r.seats.occupied))
    equal("no-busy",nil,next(d.r.busy))
    h.input.position=d.r.def.boundary.center
    equal("reentry","activate",h.run(0.1).status)
    equal("new-tasks",4,h.tasks)
    local draft=mutable(d.r.def)
    draft.name="Revised site"
    assert(w:apply(Territories.command(w.state,draft)))
    equal("obsolete","closed",h.run(0.1).status)
    equal("repeated","closed",h.run(0.1).status)
    equal("balanced",h.tasks,h.stops)
    d,h,t,u,w=setup(aligned,2)
    h.input.activities.conversation=true
    h.run(0)
    w.suspended=true
    equal("suspended","closed",h.run(0).status)
    equal("no-cross-world-stops",0,h.stops)
    equal("cleared",nil,next(d.r.busy))
    equal("released",nil,next(d.r.seats.claims))
end)

test("daily-routes",function()
    for _,style in ipairs({"stop","loop","reverse"}) do
        local d,h,t=setup(function(def) route(def) def.routes[1].style=style end,1)
        h.run(0)
        for i=1,2 do
            h[t].position=h[t].task.position
            h.run(0.1)
            equal("dwell","dwell",d.r.busy[t].phase)
            h.run(i)
            h.run(0.1)
        end
        if style=="stop" then
            equal("stopped",nil,d.r.busy[t])
            equal("no-restart",0,h.run(30).jobs)
            equal("two-only",2,h.tasks)
        else
            equal("first-point",118,h[t].task.position[1])
            equal("three-orders",3,h.tasks)
        end
    end
end)

test("daily-exhausted",function()
    local d,h,t=setup(route,1)
    h.run(0)
    h[t].blocked=true
    for attempt=1,2 do
        h.run(0.1)
        equal("backoff",attempt,d.r.busy[t].retries)
        h.run(attempt)
    end
    h.run(0.1)
    equal("release",nil,d.r.busy[t])
    equal("exhausted",true,d.stopped[t])
    equal("no-reset",0,h.run(60).jobs)
    equal("no-dispatch-on-blocked-retries",1,h.tasks)
    h.input.position={300,-440,14}
    h.run(0.1)
    h.run(10)
    h.input.position=d.r.def.boundary.center
    h[t].blocked=false
    equal("fresh-visit",1,h.run(0.1).jobs)
    equal("new-route",2,h.tasks)
end)

test("daily-weight",function()
    local d,h,t,u,w=setup(function(def)
        benches(def)
        def.activitySpots[1].weight=0
    end,2)
    h.input.activities={rest=true,watch=true}
    h.input.objects={bench="seat"}
    h.input.movement=false
    local streams=w.state.streams
    equal("both",2,h.run(0).jobs)
    equal("weighted","watch",d.r.busy[t].spot.type)
    equal("also-watch","watch",d.r.busy[u].spot.type)
    equal("distinct",false,d.r.busy[t].claim.keys[1]==d.r.busy[u].claim.keys[1])
    equal("stream-isolation",streams,w.state.streams)
    h.input.activities={}
    equal("stop-both",2,h.run(0.1,0).cancelled)
    equal("release-both",nil,next(d.r.seats.occupied))
    equal("no-support",0,h.run(60).jobs)
end)
end

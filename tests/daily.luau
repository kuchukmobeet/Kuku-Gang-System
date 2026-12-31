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

-- Uses the same tracked transport as the cancellation and recovery experiments.
do
local Field = require("@/field")
local Placement = require("@/placement")
local Wardrobe = require("@/wardrobe")
local function bound(w, adapter, count)
    local n, t = harness(w)
    local tickets = n.allocate(count or 1)
    for i, ticket in ipairs(tickets) do
        n.results[i] = {2, if i == 1 then a else b}
        assert(t:poll(ticket))
    end
    return Field.new(t, adapter), tickets[1], n, tickets[2]
end

test("field-samples", function()
    local o = {position={4,5,8}, hit=true, z=7, nav=true, floor=true, clockPaused=false, pauseFlag=false,
        session={}, timer=100,worldReady=true,menu="hidden",menuEpoch=0}
    local prior = table.clone(o)
    prior.timer=90
    equal("playing",true,Field.sample(prior,o).ready)
    o.worldReady=nil
    equal("unknown-load",false,Field.sample(prior,o).ready)
    o.worldReady=true
    equal("first-unknown","unknown",Field.sample(nil,o).pause)
    equal("silent","unknown",Field.sample(o,o).pause)
    o.pauseFlag=true
    equal("flag-wins","paused",Field.sample(prior,o).pause)
    equal("pause-fence",nil,Placement.height(o.position,"probe",Field.sample(prior,o),true))
    o.pauseFlag,o.clockPaused=false,true
    equal("clock-wins",false,Field.sample(prior,o).ready)
    o.clockPaused=false
    o.hit=false
    local fallback=Field.sample(prior,o)
    equal("fallback-height",8,fallback.z)
    equal("fallback",false,fallback.ready)
    equal("not-live",nil,Placement.height(o.position,"probe",fallback,true))
    o.hit=nil
    equal("unknown","unknown",Field.sample(prior,o).status)
    o.hit,o.nav=true,false
    equal("no-nav",false,Field.sample(prior,o).ready)
    o.nav,o.session=true,{}
    equal("other-world",false,Field.sample(prior,o).ready)
end)

local requestHandle=string.rep("\0",15).."r"
local firstItem,secondItem="0xF000000000000001","0xF000000000000002"
local function wardrobeFixture(default)
    local patch=mutable(PATCHES)
    if not default then patch.npcPresets[1].lookId="cap" end
    local host={worn="default", released={}, writes=0, ready="pending", original={head=2,skin=4,hair=5,body=7,eyes=9}}
    function host.body() return host.original end
    function host.look() return host.worn end
    function host.supportsOutfit(_,name,hash)
        return not host.unsupported and name=="a_m_y_skater_01" and hash=="0x12345678"
    end
    function host.outfit() return {owned=true,id=if host.refuse then string.rep("\0",16) else requestHandle} end
    function host.collection() return {owned=not host.borrowed,id=8} end
    function host.prepare(_,collection,outfit,body)
        return collection==8 and outfit==requestHandle and body.head==2 and not host.bad
    end
    host.items={firstItem,firstItem,secondItem}
    function host.collectionItems(_,id) assert(id==8) return host.items end
    function host.load(_,id) return id==8 end
    function host.collectionBody() return if host.damage then {head=9} else host.original end
    function host.poll(_,stage,id)
        assert((stage=="stream" and id==requestHandle) or (stage=="appearance" and id==8))
        return host.ready
    end
    function host.outfitItems(_,id)
        assert(id==requestHandle)
        return host.requestItems or host.items
    end
    function host.apply(_,handle,request,id)
        assert(handle==a and request==requestHandle and id==8)
        host.writes+=1
        return not host.reject
    end
    function host.release(kind,id)
        assert((kind=="outfit" and id==requestHandle) or (kind=="collection" and id==8))
        table.insert(host.released,kind)
        return not host.lost
    end
    local field,ticket,n=bound(populated(uniformPool(),patch),host)
    return Wardrobe.new(field,1),ticket,host,n
end

test("pause-resume",function()
    local prior={timer=1154224,session={},worldReady=true,clockPaused=false,pauseFlag=false}
    prior.menu,prior.menuEpoch="hidden",1
    local o={timer=1154241,session=prior.session,worldReady=true,clockPaused=false,pauseFlag=false,
        position={-2352.713,-5522.367,7.018},hit=true,z=5.991,nav=true,floor=true,deltaSeconds=0.25}
    o.menu,o.menuEpoch="hidden",2
    local gap=Field.sample(prior,o)
    equal("untrusted-delta",true,gap.gap)
    equal("not-a-menu-detector","unknown",gap.pause)
    equal("no-catch-up",0,gap.elapsedMs)
    equal("hold-placement",false,gap.ready)
    prior=table.clone(o)
    o.timer,o.deltaSeconds=1154263,0.022
    equal("new-baseline",22,Field.sample(prior,o).elapsedMs)
    equal("recovered",true,Field.sample(prior,o).ready)
    o.timer+=500
    equal("timer-jump",0,Field.sample(prior,o).elapsedMs)
    o.timer,prior.pauseFlag=1154263,true
    equal("resume",false,Field.sample(prior,o).ready)
end)

test("pause-independent",function()
    local a={timer=10,session={},worldReady=true,clockPaused=false,pauseFlag=false,
        position={1,2,4},hit=true,z=3,nav=true,floor=true,menu="hidden",menuEpoch=3}
    local b=table.clone(a)
    b.timer,b.menu=27,"visible"
    equal("visible-before-flags","paused",Field.sample(a,b).pause)
    equal("no-menu-placement",false,Field.sample(a,b).ready)
    b.menu="unknown"
    equal("unavailable","unknown",Field.sample(a,b).pause)
    b.menu=nil
    equal("no-reader",0,Field.sample(a,b).elapsedMs)
    b.menu,b.menuEpoch="hidden",4
    equal("whole-menu-between-ticks",false,Field.sample(a,b).ready)
    equal("no-credit-across-menu",0,Field.sample(a,b).elapsedMs)
    a=table.clone(b)
    b.timer=44
    equal("consecutive",17,Field.sample(a,b).elapsedMs)
    a.worldReady=false
    equal("loading-or-child-menu",false,Field.sample(a,b).ready)
    a.worldReady,a.pauseFlag=true,nil
    equal("missing-prior-flag",false,Field.sample(a,b).ready)
end)

test("outfit-inventory",function()
    local q,t,h=wardrobeFixture()
    h.ready="ready"
    local old=assert(q:start(t,0,100))
    equal("cancel-pending","cancelled",q:cancel(old))
    local job=assert(q:start(t,1,100))
    equal("handle-reused",requestHandle,job.outfit)
    equal("old-cannot-poll","stale",q:tick(old,2))
    equal("old-cannot-release","stale",q:cancel(old))
    equal("new-still-owned",1,#h.released)
    equal("load","appearance",q:tick(job,2))
    h.items[1],h.items[3]=secondItem:lower(),firstItem
    equal("reordered","verify",q:tick(job,3))
    h.worn="cap"
    equal("confirmed","applied",q:tick(job,4))
    equal("applied-once",1,h.writes)
    for _,bad in ipairs({
        {firstItem,secondItem,secondItem}, {firstItem,secondItem},
        {firstItem,firstItem,secondItem,secondItem}, {}, {"0x0000000000000000"},
        {firstItem,firstItem,"0xF00000000000000Z"}
    }) do
        q,t,h=wardrobeFixture()
        h.ready="ready"
        job=assert(q:start(t,0,100))
        equal("prepared","appearance",q:tick(job,1))
        h.items=bad
        equal("bad-items","items-changed",q:tick(job,2))
        equal("no-change",0,h.writes)
        equal("released",2,#h.released)
    end
    q,t,h=wardrobeFixture()
    h.ready="ready"
    h.collection=function() return {owned=true,id=0x1FFFF} end
    equal("invalid-collection","refused",q:tick(assert(q:start(t,0,100)),1))
    equal("no-invalid-release","outfit",table.concat(h.released))
    h.outfit=function() return {owned=true,id="short"} end
    local _,reason=q:start(t,2,100)
    equal("invalid-handle","cleanup-unconfirmed",reason)
    equal("no-retry",nil,q:start(t,3,100))
end)

test("outfit-request-mismatch",function()
    local q,t,h=wardrobeFixture()
    local job=assert(q:start(t,0,100))
    h.ready="ready"
    equal("load","appearance",q:tick(job,1))
    h.requestItems={firstItem,secondItem}
    equal("different-inventory","outfit-mismatch",q:tick(job,2))
    equal("no-write",0,h.writes)
    equal("both-freed","collection,outfit",table.concat(h.released,","))
end)

test("outfit-confirm",function()
    local q,t,h=wardrobeFixture(true)
    equal("default","model-default",q:tick(assert(q:start(t,0,100)),1))
    equal("unchanged",0,h.writes+#h.released)
    q,t,h=wardrobeFixture()
    local job=assert(q:start(t,0,100))
    equal("waiting","pending",q:tick(job,1))
    h.ready="ready"
    equal("load","appearance",q:tick(job,2))
    h.ready="pending"
    equal("still-waiting","pending",q:tick(job,3))
    equal("no-premature-apply",0,h.writes)
    h.ready="ready"
    equal("verify","verify",q:tick(job,4))
    equal("no-assumed-success","awaiting-readback",q:tick(job,5))
    h.worn="cap"
    equal("applied","applied",q:tick(job,6))
    equal("apply-once",1,h.writes)
    equal("record","cap",q.queue.applied[t.memberId].lookId)
    equal("both-freed","collection,outfit",table.concat(h.released,","))
    equal("no-holds",nil,next(q.held))
end)

test("outfit-cancel",function()
    local q,t,h,n=wardrobeFixture()
    h.unsupported=true
    equal("foreign",nil,q:start(t,0,100))
    h.unsupported,h.refuse=false,true
    equal("rejected",nil,q:start(t,0,100))
    h.refuse=false
    local job=assert(q:start(t,0,100))
    equal("timeout","timeout",q:tick(job,100))
    h.ready="ready"
    local retry=assert(q:start(t,101,100))
    equal("late","stale",q:tick(job,102))
    equal("load","appearance",q:tick(retry,103))
    equal("cancel","cancelled",q:cancel(retry))
    equal("cancel-again","stale",q:cancel(retry))
    equal("late-ready","stale",q:tick(retry,104))
    equal("no-apply",0,h.writes)
    equal("no-respawn",1,n.count)
    equal("release-once","outfit,collection,outfit",table.concat(h.released,","))
end)

test("outfit-cleanup",function()
    local q,t,h,n=wardrobeFixture()
    h.ready="ready"
    for _,kind in ipairs({"borrowed","bad","damage","reject","lost"}) do
        h[kind]=true
        local job=assert(q:start(t,0,100))
        local status=q:tick(job,1)
        if status=="appearance" then status=q:tick(job,2) end
        if status=="verify" then status=q:cancel(job) end
        local expected={borrowed="refused",bad="prepare-failed",damage="body-changed",reject="apply-failed",lost="cleanup-unconfirmed"}
        equal(kind,expected[kind],status)
        equal("own-only",if kind=="borrowed" then 1 else 2,#h.released)
        h.released,h[kind]={},false
    end
    equal("no-unsafe-retry",nil,q:start(t,10,100))
    equal("same-binding",1,n.count)
    q,t,h=wardrobeFixture()
    h.original.hair=nil
    local _,reason=q:start(t,0,100)
    equal("missing-body","unknown-body",reason)
    h.original.hair=5
    h.outfit=function() return nil end
    _,reason=q:start(t,0,100)
    equal("ambiguous","cleanup-unconfirmed",reason)
    equal("no-invented-release",0,#h.released)
    equal("still-held",false,q:close())
end)

require("@/prop_tests")(test,equal,wardrobeFixture,bound,populated)

test("prop-retire",function()
    local q,t,h,n=wardrobeFixture()
    local state, deletes="owned",0
    local absence={frame=1,exists=true,lifetime="unknown"}
    function h.propAbsence(_,id) assert(id=="prop-1:2") return absence end
    function h.createProp() return "prop-1:2" end
    function h.propState(_,id) assert(id=="prop-1:2") return state end
    function h.attach(_,handle) assert(handle==a) state="attached" return true end
    function h.detach() state="owned" return true end
    function h.retireProp() deletes+=1 return true end
    assert(q:attach(t,"bag"))
    equal("no-double",false,q:attach(t,"bag"))
    equal("detach",false,q:detach(t))
    equal("delete",false,q:detach(t))
    equal("pending",false,q:detach(t))
    equal("still-counted",1,q.queue.propCount)
    state="missing"
    equal("missing-alone",false,q:detach(t))
    absence.exists,absence.lifetime=false,"missing"
    for frame=2,5 do
        absence.frame=frame
        equal("not-yet",false,q:detach(t))
        equal("same-frame",false,q:detach(t))
    end
    absence.frame,absence.lifetime=6,"unknown"
    equal("interrupted-proof",false,q:detach(t))
    absence.lifetime="missing"
    for frame=7,10 do
        absence.frame=frame
        equal("rebuild-evidence",false,q:detach(t))
    end
    absence.frame=11
    equal("retired",true,q:detach(t))
    equal("zero",0,q.queue.propCount)
    equal("one-delete",1,deletes)
    state="owned"
    assert(q:attach(t,"bag"))
    n.cfg.reuse="different-generation"
    equal("deny-stale",false,q:detach(t))
    equal("never-retarget","attached",state)
end)

test("prop-duplicate",function()
    local calls=0
    local host={
        createProp=function() return "object:00AA:001" end,
        propState=function() return "owned" end,
        attach=function() calls+=1 return true end,
        retireProp=function() error("ambiguous object") end,
    }
    local f,t,_,u=bound(populated(),host,2)
    local q=Wardrobe.new(f,2)
    assert(q:attach(t,"bag"))
    equal("conflicting-owner",false,q:attach(u,"bag"))
    equal("one-write",1,calls)
    equal("hold-both",false,q:close())
    equal("no-lost-capacity",2,q.queue.propCount)
    equal("both-charged",true,q.props[t].stage=="held" and q.props[u].stage=="held")
end)

test("prop-replaced",function()
    local q,t,h=wardrobeFixture()
    local state,deletes="owned",0
    function h.createProp() return "object:00AA:001" end
    function h.propState() return state end
    function h.attach() state="attached" return true end
    function h.detach() state="owned" return true end
    function h.retireProp() deletes+=1 state="missing" return true end
    function h.propAbsence() return {frame=1,exists=false,lifetime="missing",replaced=true} end
    assert(q:attach(t,"bag"))
    q:detach(t)
    q:detach(t)
    equal("held",false,q:close())
    equal("no-retry",false,q:close())
    equal("charged",1,q.queue.propCount)
    equal("once",1,deletes)
end)

test("attribute-readback",function()
    local w,h=customized(),{activity="vanilla",writes=0}
    function h.setMaximum(_,handle,value) assert(handle==a) h.maximum=math.min(value,140) return true end
    function h.getMaximum() return h.maximum end
    function h.setHealth() error("must not write after clamping") end
    function h.getActivity() return h.activity end
    function h.setActivity(_,handle,value)
        assert(handle==a)
        h.writes+=1
        if not h.ignore then h.activity=value end
        return true
    end
    local field,t,n=bound(w,h)
    local control=field:attributes()
    equal("clamped",false,control:health(t,"initialize"))
    equal("intended",150,control.readbacks[t.memberId].requestedMax)
    equal("observed",140,control.readbacks[t.memberId].maximum)
    equal("suspended",true,w.state.records[t.memberId].data.health.suspended)
    assert(control:start(t))
    w:advance(0.5,true)
    control:tick()
    equal("verified","vanilla",h.activity)
    assert(control:start(t))
    h.ignore=true
    equal("false-success",false,control:interrupt(t))
    equal("diagnostic","restore-unconfirmed",control.diagnostics[t.memberId])
    n.cfg.disowned=true
    equal("lost-owner",false,control:start(t))
    equal("no-reissue",4,h.writes)
    function h.setMaximum(_,_,value) h.maximum=value return true end
    function h.setHealth(_,_,value) h.current=value-1 return true end
    function h.getHealth() return h.current end
    field,t=bound(customized(),h)
    control=field:attributes()
    equal("current-clamped",false,control:health(t,"initialize"))
    local observed=control.readbacks[t.memberId]
    equal("actual",observed.requested-1,observed.health)
    equal("no-auto-heal",false,control:health(t,"initialize"))
    function h.setHealth(_,_,value) h.current=value h.maximum+=5 return true end
    field,t=bound(customized(),h)
    control=field:attributes()
    local ok,reason=control:health(t,"initialize")
    equal("changed-cap",false,ok)
    equal("cap-diagnostic","maximum-changed",reason)
    equal("cap-after",155,control.readbacks[t.memberId].finalMaximum)
    equal("no-cap-rewrite",false,control:health(t,"initialize"))
end)
local G = require("@/geometry")
local Territories = require("@/territories")
local Routines = require("@/routines")

test("field-close",function()
    for _,lost in ipairs({false,true}) do
        local q,t,h=wardrobeFixture()
        local job=assert(q:start(t,0,100))
        h.ready="ready"
        equal("collection","appearance",q:tick(job,1))
        if lost then q.field.tracker.world.suspended=true end
        equal("drained",not lost,q:close())
        equal("repeat",not lost,q:close())
        equal("safe-cleanup",if lost then 0 else 2,#h.released)
        equal("late","stale",q:tick(job,2))
        equal("closed",nil,q:start(t,3,100))
    end
    local w=populated()
    local field,t=bound(w,{task=function() w.suspended=true return true end})
    equal("suspend-on-write",false,field:perform(t,"task"))
    equal("sealed",true,field.tracker.sealed)
    field,t=bound(populated(),{task=function() return nil end})
    equal("ambiguous",false,field:perform(t,"task"))
    equal("quarantine",1,field:counts(t.territoryId,1).quarantined)
end)

test("field-counts",function()
    local w=populated()
    local n,t=harness(w)
    local f=Field.new(t,{})
    local attempts=0
    local blocked=n.allocate(2,nil,function(p,anchor)
        local sample=ground(p)
        attempts+=1
        if anchor.id=="courtyard_entry" then sample.z=100 else sample.traversal=false end
        return sample
    end)
    equal("wrong-floor-or-blocked",0,#blocked)
    equal("bounded",true,attempts>=2 and attempts<=16)
    equal("nothing-sent",0,n.count)
    local tickets=n.allocate(2)
    local first,second=tickets[1],tickets[2]
    equal("anchors",false,first.anchorId==second.anchorId)
    equal("spacing",true,G.distance(first.position,second.position)>=math.max(first.spacing,second.spacing))
    local c=f:counts(first.territoryId,6)
    equal("requested",6,c.requested)
    equal("pending",2,c.pending)
    equal("shortfall",4,c.shortfall)
    n.results[1],n.results[2]={2,a},{2,a}
    assert(t:poll(first))
    t:poll(second)
    c=f:counts(first.territoryId,6)
    equal("present",1,c.present)
    equal("quarantine",1,c.quarantined)
    equal("no-overbook",2,t.ledger.count)
    w.suspended=true
    equal("lost-session",2,f:counts(first.territoryId,6).quarantined)
end)

local function fixture(change,count,persist)
    local w=populated()
    local def
    if persist then
        local draft=mutable(w.state.records[site().id].data)
        change(draft)
        assert(w:apply(Territories.command(w.state,draft)))
        def=w.state.records[draft.id].data
    else
        def=assert(Territories.compile(site(change),HARBOR))
    end
    local host={tasks=0,stops=0}
    function host.sense(ticket) return host[ticket] end
    function host.task(ticket,_,token)
        assert(host[ticket].task==false)
        if host.refuse==ticket then return false end
        host.tasks+=1
        if token.phase=="align" then host[ticket].facing=false end
        host[ticket].task=token
        return true
    end
    function host.stopTask(ticket,_,token)
        assert(host[ticket].task==token)
        host.stops+=1
        host[ticket].task=false
        return true
    end
    local field,t,n,u=bound(w,host,count)
    for _,ticket in ipairs({t,u}) do
        host[ticket]={position=def.boundary.center,interrupted=false,task=false}
    end
    local r=Routines.new(field,def,91)
    function host.time(ms,minute,away)
        return r:observe(ms,if away then {300,-440,14} else def.boundary.center,minute)
    end
    equal("entry","activate",host.time(0))
    return r,host,t,u,n
end

test("route-progress",function()
    local r,h,t=fixture(route)
    local j=assert(r:start({t}))
    equal("first","move",r:step(j))
    h.time(4900)
    h[t].position={119,-438,14}
    equal("closer","move",r:step(j))
    h.time(5500)
    h[t].position={118,-438,17}
    equal("wrong-floor","move",r:step(j))
    h[t].position=h[t].task.position
    equal("arrival","dwell",r:step(j))
    h.time(6499)
    equal("pause","dwell",r:step(j))
    equal("one-order",1,h.tasks)
    h.time(6500)
    equal("next","move",r:step(j))
    r:step(j)
    equal("west",108,h[t].task.position[1])
    h[t].position=h[t].task.position
    equal("second","dwell",r:step(j))
    h.time(8500)
    r:step(j)
    r:step(j)
    equal("reverse",118,h[t].task.position[1])
    h[t].task="combat"
    equal("superseded","interrupted",r:step(j))
    equal("untouched","combat",h[t].task)
    equal("no-restart",nil,r:start({t}))
end)

test("route-blocked",function()
    local r,h,t=fixture(route)
    local j=assert(r:start({t}))
    r:step(j)
    h.time(5000)
    equal("stalled","backoff",r:step(j))
    h.time(5999)
    equal("no-early-retry","backoff",r:step(j))
    h.time(6000)
    r:step(j)
    h[t].blocked=true
    equal("blocked","backoff",r:step(j))
    h.time(8000)
    r:step(j)
    equal("bounded","exhausted",r:step(j))
    equal("terminal","exhausted",r:step(j))
    equal("occupied-retry-skipped",2,h.tasks)
    equal("cleared",2,h.stops)
    equal("released",nil,next(r.busy))
end)

local function arrive(r,h,tickets)
    local job=assert(r:start(tickets,"conversation_corner"))
    equal("approach","approach",r:step(job))
    for _,t in ipairs(tickets) do h[t].position=h[t].task.position end
    equal("align","align",r:step(job))
    r:step(job)
    for _,t in ipairs(tickets) do h[t].position=h[t].task.position end
    equal("must-face","align",r:step(job))
    for _,t in ipairs(tickets) do h[t].facing=true end
    equal("stale-facing","align",r:step(job))
    for _,t in ipairs(tickets) do h[t].facingTask=h[t].task end
    equal("together","perform",r:step(job))
    equal("started","perform",r:step(job))
    return job
end

test("social-pair",function()
    local r,h,t,u=fixture(aligned,2)
    equal("same-actor",nil,r:start({t,t},"conversation_corner"))
    local j=arrive(r,h,{t,u})
    equal("distinct",false,h[t].position==h[u].position)
    equal("face-east",h[u].position,h[t].task.face)
    equal("face-west",h[t].position,h[u].task.face)
    equal("activity","conversation",h[t].task.activity)
    equal("exclusive",nil,r:start({u}))
    h[u].task="combat"
    equal("stop-both","interrupted",r:step(j))
    equal("stop-first",false,h[t].task)
    equal("preserve-other","combat",h[u].task)
    equal("no-claims",nil,next(r.seats.occupied))
    equal("free",nil,next(r.busy))
    h[u].task=false
    h.time(30000)
    h.refuse=u
    local retry=assert(r:start({t,u},"conversation_corner"))
    equal("partial-approach","refused",r:step(retry))
    equal("rollback",false,h[t].task)
    equal("no-leak",nil,next(r.seats.occupied))
end)

test("object-loss",function()
    local r,h,t=fixture(function(d)
        aligned(d)
        local spot=d.activitySpots[1]
        spot.type,spot.requiresPartner,spot.objectId,spot.fallback="rest",false,"bench","skip"
        d.objects={{id="bench",kind="existing",expectedType="seat",position=spot.position}}
    end)
    equal("mismatch",false,r.seats:observe("bench","box"))
    equal("denied",nil,r:start({t},"conversation_corner"))
    assert(r.seats:observe("bench","seat"))
    local j=arrive(r,h,{t})
    equal("target","bench",h[t].task.objectId)
    r.seats:observe("bench",nil)
    equal("fallback","skip",r:step(j))
    equal("stop",false,h[t].task)
    equal("free",nil,next(r.seats.occupied))
    assert(r.seats:observe("bench","seat"))
    equal("cooldown",nil,r:start({t},"conversation_corner"))
    h.time(30000)
    local again=arrive(r,h,{t})
    h.time(again.untilMs)
    equal("complete","complete",r:step(again))
    equal("balanced",h.tasks,h.stops)
end)

test("wander-schedule",function()
    local r,h,t=fixture(windows)
    local j=assert(r:start({t}))
    local previous
    for i=1,3 do
        r:step(j)
        local p=h[t].task.position
        equal("bounded",true,G.distance(p,r.def.boundary.center)<=15)
        h[t].position=p
        equal("arrival","dwell",r:step(j))
        local wait=j.untilMs-r.now
        equal("varies",true,wait~=previous and wait>=3000 and wait<=12000)
        previous=wait
        h.time(j.untilMs)
        r:step(j)
    end
    local now=r.now
    h.time(now,0)
    local _,count,profile=h.time(now+2000,0)
    equal("night","night",profile)
    equal("gradual",4,count)
    for i=1,2 do
        r:step(j)
        now=r.now
        equal("exit","grace",h.time(now,0,true))
        equal("no-tasks","waiting",r:step(j))
        equal("retire","retire",h.time(now+10000,0,true))
        equal("drained",nil,next(r.busy))
        equal("back","activate",h.time(now+11000,0))
        if i==1 then j=assert(r:start({t})) end
    end
    equal("issued",5,h.tasks)
    equal("balanced",h.tasks,h.stops)
end)

require("@/daily_tests")(test,equal,fixture,aligned,route,windows,mutable,startWar)

-- One integration exercise across separate host ticks. The game lifecycle
-- is synthetic. All Kuku storage, UI, conflict and binding paths are real.
do
local Slots=require("@/slots")
local UI=require("@/ui")
local Conflicts=require("@/conflicts")
local function begin()
    local patch=mutable(PATCHES)
    patch.npcPresets[1].lookId="cap"
    patch.aiTypes[1].maxHealth,patch.aiTypes[1].initialHealth=150,115
    local support={minHealth=1,maxHealth=200,readback=true}
    local w=populated(uniformPool(),patch,support)
    local sample={position={125,-440,14.947},hit=true,floorZ=14,air=false,health=63}
    local f,t,n=bound(w,{snapshot=function() return sample end})
    assert(startWar(w,true))
    w:advance(4,true)
    assert(f:capture(t,"war"))
    local store=memoryStore()
    local slots=Slots.new(store,nil,nil,support)
    slots:activate(w,"Harbor",nil,0,"new")
    assert(slots:scan())
    assert(slots:flush())
    local host,guard=monitor(slots,f.tracker)
    local ui=UI.new(w,{playing=function() return true end})
    ui.slots=slots
    ui.queue={{action="invalid-stale-command"}}
    ui.step=45
    local time=w.state.clock.worldTimeMs
    host.replace()
    ui:tick(90)
    equal("suspended",true,slots.suspended)
    equal("no-time",time,w.state.clock.worldTimeMs)
    equal("no-stale-apply",false,f.tracker:write(t,n.apply))
    equal("old-held",1,f.tracker.ledger.count)
    return {slots=slots,store=store,w=w,ui=ui,host=host,old=t,tracker=f.tracker,n=n,time=time,
        generation=war(w).generation,model=w.state.records[t.memberId].data.model,guard=guard}
end
local function nextFrame(x)
    x.host.current.frame+=1
    x.ui:tick(90)
end
local x
test("save-war-begin",function() x=begin() end)
test("save-war-stage",function()
    nextFrame(x)
    equal("settle-first","settling",x.slots.status)
    nextFrame(x)
    equal("staged","preparing",x.slots.status)
    equal("invisible",x.w,x.ui.world)
    equal("no-early-release",1,x.tracker.ledger.count)
end)
test("save-war-recover",function()
    for _=1,3 do nextFrame(x) end
    local w=x.slots.world
    equal("installed","recovered",x.slots.status)
    equal("fresh-session",false,w.state.sessionId==x.old.sessionId)
    equal("adopt",w,x.ui.world)
    equal("no-old-commands",0,#x.ui.queue)
    equal("no-time-jump",x.time,w.state.clock.worldTimeMs)
    equal("war-time",x.time,war(w).elapsedMs)
    equal("offscreen-until-entry","offscreen",war(w).mode)
    equal("no-physical",0,x.tracker.ledger.count)
    equal("no-old-native",0,x.n.writes+x.n.deletes)
    equal("no-writeback",1,x.store.writes)
    equal("new-handoff-dirty",true,x.slots:isDirty())
    equal("old-suspended",true,x.w.suspended)
end)
test("save-war-return",function()
    local w=x.slots.world
    local id=x.old.memberId
    local n,transport=harness(w)
    local function reserve() return Conflicts.restore(w,"war",transport.ledger,1,{[id]=true},ground) end
    equal("no-blind-spawn",0,#reserve())
    Conflicts.transitions(w,{[war(w).area]="activate"})
    Conflicts.pump(w,8)
    local t=assert(reserve()[1])
    equal("same-member",id,t.memberId)
    equal("new-attempt",true,t.conflictGeneration>x.generation)
    equal("model",x.model,w.state.records[id].data.model)
    equal("same-look","cap",w.state.records[id].data.lookId)
    equal("observed-x",125,t.position[1])
    equal("observed-y",-440,t.position[2])
    equal("floor",14,t.position[3])
    assert(transport:submit(t))
    n.results[1]={2,a} -- the synthetic host reuses both request and handle
    assert(transport:poll(t))
    local hp,maximum,writes=115,100,0
    local f=Field.new(transport,{
        snapshot=function() return {position={125,-440,14.947},floorZ=14,hit=true,air=false,health=hp} end,
        look=function() return "cap" end,
        getHealth=function() return hp end,getMaximum=function() return maximum end,
        setMaximum=function(_,_,v) maximum=v return true end,
        setHealth=function(_,_,v) writes+=1 hp=v return true end,
    })
    equal("new-binding",true,f:rejoin(t))
    equal("health",63,hp)
    equal("live","live",war(w).mode)
    equal("same-time",x.time,war(w).elapsedMs)
    equal("old-ticket",false,f:rejoin(x.old))
    equal("no-reapply",false,f:rejoin(t))
    equal("restored-once",1,writes)
    equal("no-duplicate",0,#reserve())
    x=nil
end)
test("save-war-rollback",function()
    local y=begin()
    nextFrame(y)
    nextFrame(y)
    nextFrame(y)
    y.store.mode="unreadable"
    nextFrame(y)
    nextFrame(y)
    equal("no-partial-activation",y.w,y.slots.world)
    equal("no-release",1,y.tracker.ledger.count)
    equal("no-save",1,y.store.writes)
    equal("no-time",y.time,y.w.state.clock.worldTimeMs)
end)
end

local function returnFixture()
    local Checkpoint=require("@/checkpoint")
    local World=require("@/world")
    local Conflicts=require("@/conflicts")
    local patch=mutable(PATCHES)
    patch.npcPresets[1].lookId="cap"
    patch.aiTypes[1].maxHealth,patch.aiTypes[1].initialHealth=150,115
    local support={minHealth=1,maxHealth=200,readback=true}
    local w=populated(uniformPool(),patch,support)
    local sample={position={125,-440,14.947},hit=true,floorZ=14,air=false,health=63}
    local f,t,n=bound(w,{snapshot=function() return sample end})
    local old=w.state.records[t.memberId].data
    local runtime=Territories.new(2)
    runtime.ledger=f.tracker.ledger
    runtime.session=w.state.sessionId
    w:placeResidents(runtime,{120,-440,14},0)
    assert(startWar(w,true))
    sample.air=true
    equal("no-airborne-checkpoint",false,f:capture(t,"war"))
    sample.air=false
    assert(f:capture(t,"war"))
    w:placeResidents(runtime,{300,-440,14},0)
    w:advance(10,true)
    w:placeResidents(runtime,{300,-440,14},0)
    equal("capture","capturing",war(w).mode)
    assert(f.tracker:cancel(t))
    f.tracker:drain(t)
    equal("one-delete",1,n.deletes)
    n.absent=a
    for frame=1,5 do n.frame=frame f.tracker:drain(t) end
    equal("released",0,runtime.ledger.count)
    equal("no-stale-read",false,f:capture(t,"war"))
    w:advance(2,true)
    assert(w:apply(operation(w,"return")))
    assert(w:apply(operation(w,"settle",{settled=true})))
    local bank=assert(Checkpoint.pack(w.state,"Harbor",1))
    local restored=World.reopen(assert(Checkpoint.unpack(bank,"harbor",support)),nil,support)
    Conflicts.pump(restored,8)
    equal("elapsed",12000,war(restored).elapsedMs)
    equal("saved-health",63,war(restored).observations[t.memberId].health)
    local m,u=harness(restored)
    local fresh=Conflicts.restore(restored,"war",u.ledger,1,{[t.memberId]=true},ground)[1]
    equal("resident",t.memberId,fresh.memberId)
    equal("new-session",false,t.sessionId==fresh.sessionId)
    equal("location",125,fresh.position[1])
    local data=restored.state.records[fresh.memberId].data
    equal("model",old.model,data.model)
    equal("non-default","cap",data.lookId)
    equal("appearance",old.lookId,data.lookId)
    assert(u:submit(fresh))
    m.results[1]={2,b}
    assert(u:poll(fresh))
    equal("owned",true,u:owns(fresh))
    equal("old-rejected",false,u:owns(t))
    equal("no-extra",0,#Conflicts.restore(restored,"war",u.ledger,1,{[t.memberId]=true},ground))
    local h={hp=115,max=100,writes=0,worn="cap",p=fresh.position}
    function h.snapshot()
        return {position={h.p[1],h.p[2],h.p[3]+(h.offset or 0.947)},health=h.hp,
            hit=not h.miss,floorZ=h.p[3],air=h.air==true}
    end
    function h.look() return h.worn end
    function h.getHealth() return h.hp end
    function h.getMaximum() return h.max end
    function h.setMaximum(_,handle,value)
        assert(handle==b)
        h.writes+=1
        h.max=value
        if h.leave then assert(restored:apply(operation(restored,"leave"))) end
        return true
    end
    function h.setHealth(_,handle,value)
        assert(handle==b)
        h.writes+=1
        h.hp=if h.clamp then value-1 else value
        return true
    end
    return restored,Field.new(u,h),fresh,h,Conflicts,m
end

test("field-return",function()
    local w,f,t,h=returnFixture()
    h.worn="default"
    equal("await-look",false,f:rejoin(t))
    h.worn,h.p="cap",{125,-440,16}
    equal("wrong-floor",false,f:rejoin(t))
    equal("nothing-written",0,h.writes)
    h.p=t.position
    h.miss=true
    equal("no-ground",false,f:rejoin(t))
    h.miss,h.air=false,true
    equal("airborne",false,f:rejoin(t))
    h.air,h.offset=false,2
    equal("too-far-above-floor",false,f:rejoin(t))
    h.offset=0.947
    equal("confirm",true,f:rejoin(t))
    equal("live","live",war(w).mode)
    equal("no-heal",63,h.hp)
    equal("observed",63,w.state.records[t.memberId].data.health.observed)
    equal("pending","member_2",war(w).pending[1])
    equal("elapsed",12000,war(w).elapsedMs)
    equal("no-bind-twice",false,f:rejoin(t))
    equal("one-restore",2,h.writes)
end)

test("return-fence",function()
    local w,f,t,h,c,n=returnFixture()
    w:advance(10,true)
    equal("deadline",false,f:rejoin(t))
    equal("expired",0,#c.restore(w,"war",f.tracker.ledger,1,{member_2=true},ground))
    c.pump(w,8)
    w:advance(5,true)
    assert(w:apply(operation(w,"return")))
    c.pump(w,8)
    equal("another-attempt","restoring",war(w).mode)
    equal("new-generation",true,war(w).generation>t.conflictGeneration)
    equal("stale",false,f:rejoin(t))
    equal("no-relabel",false,w:conflictObservation(operation(w,"bound",
        {member=t.memberId,active=true,confirmed=true}),f.tracker.ledger,t))
    equal("no-overwrite",false,w:conflictObservation(operation(w,"observe",
        {member=t.memberId,at=w.state.clock.worldTimeMs,exists=true,health=115}),f.tracker.ledger,t))
    equal("unchanged",63,war(w).observations[t.memberId].health)
    equal("no-writes",0,h.writes)
    local tracker=f.tracker
    equal("blocked-until-retired",0,#c.restore(w,"war",tracker.ledger,1,{[t.memberId]=true},ground))
    assert(tracker:cancel(t))
    tracker:drain(t)
    equal("only-stale",b,n.deleted)
    n.absent=b
    for frame=1,5 do n.frame=frame tracker:drain(t) end
    equal("one-delete",1,n.deletes)
    equal("free",0,tracker.ledger.count)
    local retry=c.restore(w,"war",tracker.ledger,1,{[t.memberId]=true},ground)[1]
    equal("same-member",t.memberId,retry.memberId)
    equal("correct-attempt",war(w).generation,retry.conflictGeneration)
    equal("no-old-authority",false,f:rejoin(t))
end)

test("return-clamp",function()
    local w,f,t,h=returnFixture()
    h.clamp=true
    equal("clamp",false,f:rejoin(t))
    equal("partial",62,h.hp)
    equal("suspended",true,w.state.records[t.memberId].data.health.suspended)
    equal("no-retry",false,f:rejoin(t))
    equal("no-double",2,h.writes)
    equal("hold","restoring",war(w).mode)
end)

test("return-interrupt",function()
    local w,f,t,h=returnFixture()
    h.leave=true
    equal("aborted",false,f:rejoin(t))
    equal("maximum-only",1,h.writes)
    equal("offscreen","offscreen",war(w).mode)
    equal("no-retry",false,f:rejoin(t))
    equal("unchanged",115,h.hp)
end)
end

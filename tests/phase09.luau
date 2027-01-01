local Ownership=require("@/ownership")
local function guarded()
    local req=request(site(),3)
    req.sessionId=table.freeze({})
    local ledger=Placement.new(3)
    local guard=Ownership.new(ledger,req.sessionId)
    local tickets=ledger:allocate({req},3)
    local a=assert(guard:begin(tickets[1],"model",1))
    local b=assert(guard:begin(tickets[2],"model",1))
    local proof={member=a.ticket.memberId,token=a,exists=true,isPlayer=false,player="p",handle="h",
        model="model",generation=1,identity="creation-a",session=req.sessionId,correlated=true}
    return guard,a,b,proof
end

test("ownership",function()
    local g,a,b,p=guarded()
    for key,value in pairs({token=b,member="ambient",model="other",generation=2,session={},exists=false,
        isPlayer=true,player="h",identity="",correlated=false}) do
        local bad=table.clone(p)
        bad[key]=value
        equal(key,false,g:arrive(a,bad))
    end
    p.player=nil
    equal("missing-player",false,g:arrive(a,p))
    p.player="p"
    equal("confirmed",true,g:arrive(a,p))
    equal("duplicate",false,g:arrive(a,p))
    local other=table.clone(p)
    other.token,other.member=b,b.ticket.memberId
    equal("unique",false,g:arrive(b,other))
    other.handle="another"
    equal("lifetime-alias",false,g:arrive(b,other))
    local calls=0
    local function apply() calls+=1 end
    p.identity="reused"
    equal("reuse",false,g:write(a,p,apply))
    p.identity="creation-a"
    p.exists=false
    equal("missing",false,g:write(a,p,apply))
    p.exists=true
    equal("zero-writes",0,calls)
    equal("allowed",true,g:write(a,p,apply))
    equal("once",1,calls)
    equal("retired",true,g:stop(a,"retired"))
    equal("late",false,g:write(a,p,apply))
    equal("released",nil,next(g.handles))
    equal("lifetime-released",nil,next(g.identities))
end)

test("quarantine",function()
    local g,a,b,p=guarded()
    local n=g.ledger.count
    equal("reserved",true,n>=2)
    equal("not-issued",true,g:stop(b,"unqueued"))
    equal("timeout",false,g:stop(a,"timeout"))
    equal("held",n-1,g.ledger.count)
    equal("late-arrival",false,g:arrive(a,p))
    equal("teardown",true,g:stop(a,"teardown"))
    equal("no-repeat",false,g:stop(a,"teardown"))
    equal("restored",n-2,g.ledger.count)
    equal("no-writes",0,g.writes)
    equal("no-requests",nil,next(g.requests))
    equal("disabled",false,Host.new({}).capabilities.spawning.available)
end)

do
local Tracked=require("@/tracked_peds")
local model="0x4BEC7AD8E68C98D3"
local a,b,player=string.rep("a",16),string.rep("b",16),string.rep("p",16)
local function harness(world,opts)
    local cfg=opts or {}
    local n,tracker=require("@/tracked_fake")(world,cfg,model,player,b)
    local req={def=world.state.records[AREA].data,sessionId=world.state.sessionId,watch={ready=true},
        members=Members.report(world.state,AREA).roster,live=true}
    function n.allocate(count,dispatcher,probe)
        return tracker.ledger:allocate({req},count,probe or ground,function(ticket) return (dispatcher or tracker):submit(ticket) end)
    end
    function n.apply(h)
        n.writes+=1
        n.last=h
        return true
    end
    return n,tracker
end

local monitor=require("@/transition_tests")(test,equal,Slots,memoryStore,harness,populated,a)
require("@/field_tests")(test,equal,harness,a,b,populated,mutable,PATCHES,uniformPool,customized,
    site,route,aligned,windows,HARBOR,ground,startWar,war,operation,monitor,memoryStore)

test("dual-loss",function()
    local Keeper=require("@/keeper")
    for _,mode in ipairs({"pending","active","replaced","stalled","missing","changed","interrupted"}) do
        local w=populated()
        local n,t=harness(w)
        local functions={}
        local rpc={
            provide=function(name,fn) functions[name]=fn end,
            has=function(name) return functions[name]~=nil end,
            call=function(name,...) return functions[name](...) end,
        }
        local function client(name)
            local tick
            Keeper.client({exports=rpc,on_tick=function(fn) tick=fn end},"test."..name)
            tick()
            return tick
        end
        local first=client("issuer")
        local second=client("supervisor")
        if mode=="missing" then functions["test.supervisor"]=nil end
        local keeper=Keeper.new(t,rpc,"test.")
        local ticket=n.allocate(1,keeper)[1]
        if mode=="missing" then
            equal("preflight",0,n.count)
            equal("no-reservation",0,t.ledger.count)
            continue
        end
        assert(ticket)
        if mode=="active" then n.results[1]={2,a} end
        first()
        second()
        equal("claimed","watching",keeper:tick())
        equal("never-reissue",false,keeper:submit(ticket))
        if mode=="replaced" then
            client("issuer")
            client("supervisor")
        elseif mode=="stalled" then
            for i=1,11 do equal("grace","watching",keeper:tick()) end
        else
            table.clear(functions)
        end
        equal("both-lost","draining",keeper:tick())
        local reason=if mode=="stalled" then "stalled" elseif mode=="replaced" then "unclaimed" else "missing"
        equal("loss-pair",reason.."/"..reason,keeper.loss)
        n.results[1]={2,a}
        if mode=="changed" then t.world=World.reopen(w:save()) end
        if mode=="interrupted" then n.cfg.disowned=true end
        for i=1,14 do
            n.frame=i
            if n.deleted then n.absent=n.deleted end
            keeper:tick()
            equal("never-playable",false,t:write(ticket,n.apply))
        end
        local unsafe=mode=="changed" or mode=="interrupted"
        equal("once",1,n.count)
        equal("release",if mode=="changed" then 0 else 1,n.releases)
        equal("delete",if unsafe then 0 else 1,n.deletes)
        equal("held",if unsafe then 1 else 0,t.ledger.count)
        equal("terminal",if unsafe then "quarantined" else "finished",keeper.phase)
        equal("no-write",0,n.writes)
    end
end)

for _,phase in ipairs({"pending","held","active","cancelling","retiring","confirming"}) do
    test("world-fence-"..phase,function()
        local w=populated()
        local slots=Slots.new(memoryStore())
        slots:activate(w,"Harbor",nil,0,"new")
        assert(slots:scan())
        assert(slots:flush())
        local n,t=harness(w)
        local host=monitor(slots,t)
        local tickets=n.allocate(2)
        local ticket=tickets[1]
        n.results[1]={2,a}
        if phase=="held" then t:poll(ticket,true)
        elseif phase=="active" then assert(t:poll(ticket))
        elseif phase~="pending" then
            assert(t:cancel(ticket))
            if phase~="cancelling" then t:drain(ticket) end
            if phase=="confirming" then t:drain(ticket) end
        end
        local session=w.state.sessionId
        host.replace()
        equal("same-logical-session",session,w.state.sessionId)
        equal("runtime-only",nil,w:save().physicalEpoch)
        local reads,releases,deletes=n.reads,n.releases,n.deletes
        n.results[2]={3}
        t:poll(tickets[2])
        t:drain(ticket)
        equal("write-denied",false,t:write(ticket,n.apply))
        equal("cancel-denied",false,t:cancel(ticket))
        equal("no-old-reads",reads,n.reads)
        equal("no-old-release",releases,n.releases)
        equal("no-old-delete",deletes,n.deletes)
        equal("both-held",2,t.ledger.count)
        equal("sticky",false,t:current())
        equal("foreign-session",false,t:confirmTeardown({},true))
        equal("no-proof",false,t:confirmTeardown(session,false))
        equal("still-held",2,t.ledger.count)
        equal("bare-flag",false,t:confirmTeardown(session,true))
        host.resume()
        equal("once",false,t:confirmTeardown(session,true))
        equal("empty",0,t.ledger.count)
        for _,map in ipairs({t.byTicket,t.byId,t.guard.requests,t.guard.handles,t.guard.identities}) do
            equal("empty-index",nil,next(map))
        end
        equal("stale-submit",false,t:submit(ticket))
    end)
end

test("transition-in-flight",function()
    for _,boundary in ipairs({"VISE::_CREATE_PED_TRACKED","VISE::_CREATE_RESULT","VISE::_CREATE_RELEASE"}) do
        local w=populated()
        local n,t=harness(w)
        local raw=n.call
        function n.call(name,...)
            local x,y=raw(name,...)
            if name==boundary then w.suspended=true end
            return x,y
        end
        local ticket=n.allocate(1)[1]
        n.results[1]={2,a}
        t:poll(ticket)
        w.suspended=false
        t:poll(ticket)
        equal("sealed",true,t.sealed)
        equal("one-hold",1,t.ledger.count)
        equal("no-replay",if boundary=="VISE::_CREATE_RELEASE" then 1 else 0,n.releases)
        equal("zero-deletes",0,n.deletes)
        equal("zero-access",false,t:write(ticket,n.apply))
    end
end)

test("save-reentry",function()
    local w=populated()
    local slots=Slots.new(memoryStore())
    slots:activate(w,"Harbor",nil,0,"new")
    assert(slots:scan())
    assert(slots:flush())
    local old,transport=harness(w)
    local host,guard=monitor(slots,transport)
    local ticket=old.allocate(1)[1]
    local oldSession=w.state.sessionId
    host.replace()
    equal("suspend",false,guard:step())
    old.results[1]={2,a}
    local _,why=transport:poll(ticket)
    equal("old-world-sealed","world-changed",why)
    host.resume()
    local reloaded=slots.world
    equal("same-resident",true,reloaded.state.records[ticket.memberId]~=nil)
    equal("new-session",false,reloaded.state.sessionId==oldSession)
    local _,after=transport:poll(ticket)
    equal("old-request-discarded","not-pending",after)
    equal("old-native-untouched",0,old.reads+old.releases+old.deletes)
    equal("unblocked",false,reloaded.physicalBlocked)
    equal("stale-confirmation",false,reloaded:confirmTeardown(oldSession,true))
    equal("no-second-discard",false,transport:confirmTeardown(oldSession,true))
    local fresh,current=harness(reloaded)
    local replacement=fresh.allocate(1)[1]
    equal("same-member",ticket.memberId,replacement.memberId)
    equal("same-native-number",old.count,fresh.count)
    fresh.results[1]={2,a}
    equal("reject-foreign-ticket",nil,current:poll(ticket))
    assert(current:poll(replacement))
    equal("cannot-use-old-ticket",false,current:write(ticket,fresh.apply))
    equal("no-replayed-write",false,transport:write(ticket,old.apply))
    equal("fresh-authority",true,current:write(replacement,fresh.apply))
    equal("new-release-only",1,fresh.releases)
    equal("no-old-release",0,old.releases)
end)

test("tracked-pair",function()
    local n,t=harness(populated())
    local tickets=n.allocate(2)
    local first,second=tickets[1],tickets[2]
    equal("submissions",2,n.count)
    equal("pending",nil,t:poll(first))
    n.results[2]={2,b}
    assert(t:poll(second))
    n.results[1]={2,a}
    assert(t:poll(first))
    equal("no-replay",nil,t:poll(first))
    equal("released-once",2,n.releases)
    equal("ledger-held",2,t.ledger.count)
    equal("host-slots-free",nil,next(t.byId))
    assert(t:write(first,n.apply))
    equal("member-one",a,n.last)
    assert(t:write(second,n.apply))
    equal("member-two",b,n.last)
    equal("third-party",nil,t.guard.handles[string.rep("x",16)])
end)

test("tracked-submission",function()
    local w=populated()
    for _,cfg in ipairs({{missing="VISE::_CREATE_RESULT"},{missing="VISE::_CREATE_RELEASE"},
        {missing="PED::DELETE_PED"},{missing="MISC::GET_FRAME_COUNT"},{missing="PED::IS_PED_IN_ANY_VEHICLE"},
        {missing="VISE::_CREATE_PED_TRACKED"},{noPlayer=true},{unloaded=true}}) do
        local n,t=harness(w,cfg)
        n.allocate(1)
        equal("no-submit",0,n.count)
        equal("free-before-submit",0,t.ledger.count)
    end
    for _,cfg in ipairs({{id=0},{error="VISE::_CREATE_PED_TRACKED"},{id=-1}}) do
        local n,t=harness(w,cfg)
        local tickets=n.allocate(2)
        equal("quarantine",1,t.ledger.count)
        equal("no-retry",true,t.blocked)
        equal("late-write",false,t:write(tickets[1],n.apply))
    end
    local n,t=harness(w,{id=12})
    local tickets=n.allocate(2)
    equal("duplicate-id",true,t.blocked)
    equal("no-adoption",nil,t:poll(tickets[1]))
    equal("both-held",2,t.ledger.count)
end)

test("tracked-late",function()
    local n,t=harness(populated())
    local tickets=n.allocate(2)
    assert(t:cancel(tickets[1]))
    equal("no-early-release",0,n.releases)
    n.results[1]={2,a}
    n.results[2]={3,nil}
    local _,reason=t:poll(tickets[1])
    equal("late-handle",a,t.byTicket[tickets[1]].handle)
    equal("cleanup-only","cleanup-ready",reason)
    equal("no-late-write",false,t:write(tickets[1],n.apply))
    t:poll(tickets[2])
    equal("failed-freed",1,t.ledger.count)
    equal("release-both",2,n.releases)
    equal("zero-writes",0,n.writes)
end)

test("cancel-drain",function()
    local n,t=harness(populated())
    local ticket=n.allocate(1)[1]
    equal("pending",nil,t:poll(ticket))
    assert(t:cancel(ticket))
    assert(t:cancel(ticket))
    for _=1,12 do t:drain(ticket) end
    equal("still-held",1,t.ledger.count)
    equal("no-detach",0,n.releases)
    equal("gameplay-blocked",false,t:write(ticket,n.apply))
    n.results[1]={2,a}
    local _,why=t:drain(ticket)
    equal("ready","cleanup-ready",why)
    equal("late-release",1,n.releases)
    equal("no-bind","retiring",t.ledger.bindings[ticket.memberId].status)
    equal("no-active",false,t:write(ticket,n.apply))
    equal("guard-denied",0,t.guard.writes)
    t:drain(ticket)
    equal("one-delete",1,n.deletes)
    equal("target",a,n.deleted)
    n.absent=a
    for _=1,10 do t:drain(ticket) end
    equal("same-frame",1,t.byTicket[ticket].absent)
    n.absent=nil
    n.frame+=1
    t:drain(ticket)
    equal("reappearance",0,t.byTicket[ticket].absent)
    n.absent=a
    for i=1,5 do
        n.frame+=1
        local done=t:drain(ticket)
        equal("retiring-"..i,if i==5 then true else nil,done)
        equal("held-"..i,if i==5 then 0 else 1,t.ledger.count)
    end
    equal("revoked",false,t:cancel(ticket))
    equal("stale",nil,t:drain(ticket))
    equal("no-retry",1,n.deletes)
    equal("no-writes",0,n.writes)
    for _,map in ipairs({t.byId,t.byTicket,t.guard.handles,t.guard.identities,t.guard.requests,t.ledger.bindings}) do
        equal("empty",nil,next(map))
    end
    local second=n.allocate(1)[1]
    equal("capacity-reused",ticket.memberId,second.memberId)
    assert(t:cancel(second))
    n.results[2]={3,nil}
    t:drain(second)
    equal("rejection",0,t.ledger.count)
    equal("no-cleanup-for-rejection",1,n.deletes)
end)

test("cancel-uncertain",function()
    for _,mode in ipairs({"regression","still-present"}) do
        local n,t=harness(populated())
        local ticket=n.allocate(1)[1]
        assert(t:cancel(ticket))
        n.results[1]={2,a}
        t:drain(ticket)
        t:drain(ticket)
        if mode=="regression" then n.absent=a end
        for i=1,155 do
            n.frame=if mode=="regression" and i==3 then 1 else i
            t:drain(ticket)
        end
        equal(mode.."-held",1,t.ledger.count)
        equal(mode.."-quarantined","quarantined",t.byTicket[ticket].status)
        equal(mode.."-no-retry",1,n.deletes)
    end
    for _,mode in ipairs({"player","disowned","changedResult","vehicle","releaseFailure","lost",
        "unknown","world","generation","deleteError","noReader","pollFailure","missingDelete"}) do
        local n,t=harness(populated())
        local ticket=n.allocate(1)[1]
        assert(t:cancel(ticket))
        n.cfg[mode]=true
        if mode=="pollFailure" then
            n.cfg.error="VISE::_CREATE_RESULT"
            t:drain(ticket)
            n.cfg.error=nil
        end
        n.results[1]={if mode=="unknown" then 0 else 2,if mode=="player" then player else a}
        t:drain(ticket)
        if mode=="lost" then n.cfg.disowned=true end
        if mode=="world" then t.world=World.reopen(t.world:save()) end
        if mode=="generation" then n.cfg.reuse="changed" end
        if mode=="missingDelete" then n.cfg.missing="PED::DELETE_PED" end
        t:drain(ticket)
        if mode=="noReader" then n.absent=a end
        for i=1,8 do n.frame=i t:drain(ticket) end
        equal(mode.."-no-gameplay",false,t:write(ticket,n.apply))
        equal(mode.."-held",1,t.ledger.count)
        equal(mode.."-failed-closed","quarantined",t.byTicket[ticket].status)
        equal(mode.."-deletes",if mode=="deleteError" or mode=="noReader" then 1 else 0,n.deletes)
        equal(mode.."-release",if mode=="unknown" then 0 else 1,n.releases)
    end
end)

test("tracked-proof",function()
    local w=populated()
    for _,cfg in ipairs({{gone=true},{other=true},{replacement="0x0000000000000001"},
        {playerPed=true},{disowned=true},{unknownLife=true},{error="PED::IS_PED_A_PLAYER"}}) do
        local n,t=harness(w,cfg)
        local ticket=n.allocate(1)[1]
        if ticket then
            n.results[1]={2,a}
            equal("denied",nil,t:poll(ticket))
            equal("no-mutation",false,t:write(ticket,n.apply))
        end
        equal("writes",0,n.writes)
    end
    for _,h in ipairs({player,string.rep("\0",16),"short"}) do
        local n,t=harness(w)
        local ticket=n.allocate(1)[1]
        n.results[1]={2,h}
        equal("bad-handle",nil,t:poll(ticket))
        equal("no-binding",nil,next(t.guard.handles))
    end
end)

test("tracked-identity",function()
    local w=populated()
    local n,t=harness(w)
    local tickets=n.allocate(2)
    n.results[1],n.results[2]={2,a},{2,a}
    assert(t:poll(tickets[1]))
    equal("duplicate-handle",nil,t:poll(tickets[2]))
    n.cfg.reuse="new-lifetime"
    equal("recycled",false,t:write(tickets[1],n.apply))
    n.cfg.reuse=nil
    equal("stays-blocked",false,t:write(tickets[1],n.apply))
    equal("no-writes",0,n.writes)
    local m,u=harness(w)
    local ticket=m.allocate(1)[1]
    m.results[1]={2,b}
    assert(u:poll(ticket))
    u.world=World.reopen(w:save())
    equal("switched-world",false,u:write(ticket,m.apply))
end)

test("tracked-host-loss",function()
    local w=populated()
    local n,t=harness(w)
    local ticket=n.allocate(1)[1]
    n.cfg.error="VISE::_CREATE_RESULT"
    equal("query-lost",nil,t:poll(ticket))
    n.cfg.error=nil
    n.results[1]={2,a}
    equal("read-only",nil,t:poll(ticket))
    equal("recovered-handle",a,t.byTicket[ticket].handle)
    for _,cfg in ipairs({{releaseFailure=true},{unknown=true}}) do
        local m,u=harness(w,cfg)
        local other=m.allocate(1)[1]
        m.results[1]={if cfg.unknown then 0 else 2,b}
        equal("unsafe",nil,u:poll(other))
        equal("no-retry",true,u.blocked)
        equal("detached",nil,next(u.byId))
        equal("reserved",1,u.ledger.count)
    end
end)

-- Drive the same isolated probe callbacks that run in a live VISE session.
local function probeFixture(mode)
    local n=harness(populated())
    local f={native=n,deleted=0,freed=0,submitted=0,streams=0,logs={}}
    f.on_tick=function(fn) f.tick=fn end
    f.on_unload=function(fn) f.unload=fn end
    f.log=function(s) table.insert(f.logs,s) end
    local polls,hash=0,nil
    local sites={}
    local subjects={a,b,string.rep("c",16),string.rep("d",16)}
    f.targets={}
    function n.call(key,sig,h,...)
        if key=="PLAYER::PLAYER_PED_ID" then return if n.cfg.noPlayer then nil else player end
        if key=="ENTITY::DOES_ENTITY_EXIST" then return h==player or not f.targets[h] end
        if key=="PED::IS_PED_A_PLAYER" then return h==player end
        if key=="ENTITY::GET_ENTITY_COORDS" then
            if h==player then return 10,20,4 end
            return table.unpack(sites[h])
        end
        if key=="ENTITY::GET_ENTITY_HEADING" then return 0 end
        if key=="MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD" then
            local _,_,out=...
            buffer.writef32(out,0,3)
            return true
        end
        if key=="PATH::IS_NAVMESH_LOADED_IN_AREA" or key=="ENTITY::IS_ENTITY_A_PED" then return true end
        if key=="PED::GET_CLOSEST_PED" then return mode=="occupied" end
        if key=="PATH::IS_POINT_ON_ROAD" or key=="CLOCK::_IS_CLOCK_PAUSED"
            or key=="PED::IS_PED_IN_ANY_VEHICLE" or key=="ENTITY::IS_ENTITY_DEAD" then return false end
        if key=="STREAMING::IS_MODEL_VALID" then return mode~="invalid" end
        if key=="STREAMING::IS_MODEL_A_PED" then return true end
        if key=="STREAMING::REQUEST_MODEL" then
            if mode=="missing" then error("unavailable") end
            hash=h
            return
        end
        if key=="STREAMING::HAS_MODEL_LOADED" then return mode~="timeout" end
        if key=="STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED" then f.streams+=1 return end
        if key=="VISE::_CREATE_PED_TRACKED" then
            f.submitted+=1
            sites[subjects[f.submitted]]={...}
            return if mode=="duplicate" then 7 else 6+f.submitted
        end
        if key=="VISE::_CREATE_RESULT" then
            polls+=1
            if f.submitted>2 then return 2,subjects[h-6] end
            if f.submitted==2 then
                if not f.first then f.first=h end
                if mode=="collision" then return 2,b end
                if mode=="staggered" and h==8 and polls==1 then return 1,nil end
                if mode=="swapped" then return 2,if h==7 then b else a end
                return 2,if h==7 then a else b
            end
            if polls==1 or (mode=="late" and polls<50) then return 1,nil end
            if mode=="player" then return 2,player end
            if mode=="changed" and polls>2 then return 2,b end
            return 2,a
        end
        if key=="VISE::_CREATE_RELEASE" then f.freed+=1 return h>=7 and h<=6+f.submitted end
        if key=="ENTITY::GET_ENTITY_MODEL" then return if mode=="mismatch" then "other" else hash end
        if key=="ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT" then
            return mode~="unowned" and (mode~="lost" or polls<4)
        end
        if key=="PED::DELETE_PED" then
            f.deleted+=1
            f.target=buffer.readstring(h,0,16)
            f.targets[f.target]=true
            return
        end
        error("unexpected "..key)
    end
    return f
end

local function cleanupFixture()
    local f=probeFixture("ok")
    local raw=f.native.call
    local first,reply,frame={},nil,0
    f.native.call=function(name,sig,h,...)
        if name=="MISC::GET_FRAME_COUNT" then return frame end
        if name=="VISE::_CREATE_RESULT" and not first[h] then first[h]=true return 1,nil end
        return raw(name,sig,h,...)
    end
    f.events={
        on=function(_,fn) reply=fn end,
        emit=function(_,key)
            local h=string.rep(string.char(tonumber(key:sub(9,10),16)),16)
            local token=if f.targets[h] then "missing" elseif h==player then "0001:001" elseif h==a then "0002:001" else "0003:001"
            reply(key..":"..token)
        end
    }
    function f.step(dt) frame+=1 f.tick(dt or 0.03) end
    return f
end

require("@/prop_trial_test")(test,equal,cleanupFixture,player,a)
require("@/fixture_trial_test")(test,equal,cleanupFixture,player,a)

test("cancel-bundle",function()
    for _,pair in ipairs({false,true}) do
        local f=cleanupFixture()
        runCancellation(f,true,pair)
        for _=1,50 do f.step() end
        f.unload("reload")
        local n=if pair then 2 else 1
        equal("final",string.format("[KukuCancel] drained issued=%d released=%d deletes=%d gameplay=0 slots=0 requests=0 tickets=0 guard=0 handles=0 tokens=0",n,n,n),f.logs[#f.logs])
        equal("submitted",n,f.submitted)
        equal("actual releases",n,f.freed)
        equal("actual deletes",n,f.deleted)
    end
end)

test("dual-bundle",function()
    local off=cleanupFixture()
    dual_keeper(off,false)
    equal("no-dispatch",nil,off.tick)
    for _,mode in ipairs({"pending","active","deadline","player"}) do
        local f=cleanupFixture()
        local providers={}
        f.exports={
            provide=function(name,fn) providers[name]=fn end,
            has=function(name) return providers[name]~=nil end,
            call=function(name,...) return providers[name](...) end,
        }
        local issuer,supervisor
        dual_issuer({exports=f.exports,on_tick=function(fn) issuer=fn end})
        dual_supervisor({exports=f.exports,on_tick=function(fn) supervisor=fn end})
        dual_keeper(f,true)
        for _=1,if mode=="active" then 8 else 2 do
            issuer()
            supervisor()
            f.step()
        end
        equal("dispatched",1,f.submitted)
        equal("release-before-loss",if mode=="active" then 1 else 0,f.freed)
        if mode=="player" then f.native.cfg.noPlayer=true end
        if mode~="deadline" then table.clear(providers) end
        for _=1,if mode=="deadline" then 135 else 30 do
            if mode=="deadline" then issuer() supervisor() end
            f.step(0.5)
        end
        local transcript=table.concat(f.logs," ")
        local marker=if mode=="player" then "world-changed" elseif mode=="deadline" then "test-limit" else "missing/missing"
        equal("reason",true,transcript:find(marker,1,true)~=nil)
        local retired=if mode=="player" then 0 else 1
        equal("one-dispatch",1,f.submitted)
        equal("one-release",retired,f.freed)
        equal("one-delete",retired,f.deleted)
        equal("model",retired,f.streams)
        if retired==1 then
            equal("empty","[KukuKeeper] drained issued=1 released=1 deletes=1 gameplay=0 slots=0 requests=0 tickets=0 guard=0 handles=0 tokens=0",f.logs[#f.logs])
        else
            equal("held",true,f.logs[#f.logs]:find("quarantined issued=1 released=0 deletes=0 gameplay=0 slots=1",1,true)~=nil)
        end
    end
end)

test("recovery-bundle",function()
    for _,mode in ipairs({"pending","timed","ready","active","stopped"}) do
        local f=cleanupFixture()
        local providers={}
        local function vm()
            local v={log=f.log,native=f.native,events=f.events}
            v.exports={
                provide=function(name,fn) providers[name]={v,fn} end,
                has=function(name) return providers[name]~=nil end,
                call=function(name,...) return providers[name][2](...) end,
            }
            v.on_tick=function(fn) v.tick=fn end
            v.on_unload=function(fn) v.unload=fn end
            return v
        end
        f.exports=vm().exports
        local owner=vm()
        recovery_supervisor(f,true,mode)
        recovery_owner(owner,true,mode)
        local failed=false
        for _=1,if mode=="timed" then 14 else 8 do
            f.step()
            if not failed then
                local ok,err=pcall(owner.tick)
                if not ok then
                    assert(tostring(err):find("deliberate owner tick failure",1,true))
                    failed=true
                end
            end
        end
        equal("failure",mode=="stopped",failed)
        equal("no-premature-delete",0,f.deleted)
        equal("host-held",if mode=="active" then 1 else 0,f.freed)
        if mode~="stopped" then
            owner.unload(if mode=="active" then "removed" else "reload")
            for name,item in pairs(providers) do if item[1]==owner then providers[name]=nil end end
            if mode~="active" then
                local replacement=vm()
                recovery_replacement(replacement,false,mode)
                replacement.tick()
                equal("no-replay","[KukuReplacement] attempted replay accepted=false",f.logs[#f.logs])
            end
        end
        for _=1,40 do f.step() end
        local outcome=table.concat(f.logs," ")
        local loss=if failed then "heartbeat" elseif mode=="active" then "missing" else "replaced"
        equal("correct-loss",true,outcome:find("loss="..loss,1,true)~=nil)
        equal("one-creation",1,f.submitted)
        equal("one-release",1,f.freed)
        equal("one-delete",1,f.deleted)
        equal("exact-target",a,f.target)
        equal("drained","[KukuRecovery] drained issued=1 released=1 deletes=1 gameplay=0 slots=0 requests=0 tickets=0 guard=0 handles=0 tokens=0",f.logs[#f.logs])
    end
end)

test("recovery-guard",function()
    for _,active in ipairs({true,false}) do
        for _,change in ipairs({"generation","world","disowned","identity","result"}) do
            local n,t=harness(populated())
            local ticket=n.allocate(1)[1]
            n.results[1]={2,a}
            local ok,status=t:poll(ticket,not active)
            equal("bound",active,ok==true)
            if not active then equal("pinned","ready-held",status) end
            assert(t:cancel(ticket))
            if change=="generation" then
                local state=table.clone(t.world.state)
                state.records=table.clone(state.records)
                local row=table.clone(state.records[ticket.memberId])
                row.bindingGeneration+=1
                state.records[ticket.memberId]=row
                t.world={state=state}
            elseif change=="world" then t.world=World.reopen(t.world:save())
            elseif change=="disowned" then n.cfg.disowned=true
            elseif change=="identity" then
                local prior=t.lifetime
                t.lifetime=function(h) if h==a then return "changed" end return prior(h) end
            elseif active then n.cfg.replacement="0x0000000000000001"
            else n.results[1]={2,b} end
            for i=1,10 do n.frame=i t:drain(ticket) end
            equal("held",1,t.ledger.count)
            equal("no-delete",0,n.deletes)
            equal("no-access",false,t:write(ticket,n.apply))
            equal("uncertain","quarantined",t.byTicket[ticket].status)
        end
    end
end)

test("live-probe-guard",function()
    local off=probeFixture("ok")
    runOwnershipProbe(off,false)
    equal("disarmed",nil,off.tick)
    for _,mode in ipairs({"ok","occupied","unowned","lost","player","changed","mismatch","late"}) do
        local f=probeFixture(mode)
        runOwnershipProbe(f,true)
        for _=1,100 do f.tick(0.25) end
        f.unload("reload")
        local issued=if mode=="occupied" then 0 else 1
        equal(mode.."-submitted",issued,f.submitted)
        equal(mode.."-freed",issued,f.freed)
        equal(mode.."-models",issued,f.streams)
        equal(mode.."-deletes",if mode=="ok" then 1 else 0,f.deleted)
        if mode=="ok" then
            equal("only-confirmed",a,f.target)
            equal("absent",true,string.find(f.logs[#f.logs],"confirmed absent",1,true)~=nil)
        end
    end
end)

test("pair-probe",function()
    for _,mode in ipairs({"ok","staggered","collision","swapped","duplicate"}) do
        local success=mode=="ok" or mode=="staggered"
        local f=probeFixture(mode)
        runOwnershipProbe(f,true,true)
        for _=1,100 do f.tick(0.25) end
        f.unload("reload")
        equal(mode.."-submitted",2,f.submitted)
        equal(mode.."-poll",if mode=="duplicate" then nil else 8,f.first)
        equal(mode.."-released",if mode=="duplicate" then 0 else 2,f.freed)
        equal(mode.."-stream",1,f.streams)
        equal(mode.."-deletes",if success then 2 else 0,f.deleted)
        if success then
            equal("a-confirmed",true,f.targets[a])
            equal("b-confirmed",true,f.targets[b])
            equal("all-released",true,string.find(f.logs[#f.logs],"submitted=2 held=0 deletes=2",1,true)~=nil)
            equal("absent",true,string.find(f.logs[#f.logs],"confirmed absent",1,true)~=nil)
        end
    end
end)

local Generation=require("@/generation")
test("object-lifetime",function()
    local reply,value,duplicate
    local read=Generation.object({
        on=function(name,fn) assert(name=="kuku.object.generation.v1.reply") reply=fn end,
        emit=function(name,key)
            assert(name=="kuku.object.generation.v1.read" and #key==40)
            reply(key..":"..value)
            if duplicate then reply(key..":"..value) end
        end,
    })
    value="0001:001"
    local initial=read(a)
    equal("separate-pool","object:0001:001",initial)
    value="0001:002"
    equal("recycled",false,read(a)==initial)
    value="FFFF:3FF"
    equal("last-object-slot","object:FFFF:3FF",read(a))
    duplicate=true
    equal("ambiguous",nil,read(a))
    duplicate=false
    for _,v in ipairs({"10000:000","FFFF:400","missing","object:0000:000"}) do
        value=v
        equal("reject-"..v,nil,read(a))
    end
end)
test("generation-reader",function()
    local reply,mode,old
    local read=Generation.new({
        on=function(name,fn) assert(name=="kuku.generation.v1.reply") reply=fn end,
        emit=function(name,key)
            assert(name=="kuku.generation.v1.read" and #key==40)
            if old then reply(old..":0001:001") end
            old=key
            if mode=="none" then return end
            if mode=="throw" then error("unavailable") end
            reply(key..":"..mode)
            if mode=="duplicate" then reply(key..":0002:002") end
        end,
    })
    mode="0002:001"
    equal("fresh",mode,read(a))
    for value,why in pairs({none="unavailable",throw="unavailable",duplicate="ambiguous",
        missing="missing",["4000:001"]="malformed",["0001:400"]="malformed"}) do
        mode=value
        local token,reason=read(a)
        equal("no-stale",nil,token)
        equal("reason",why,reason)
    end
    local n,t=harness(populated())
    local playerStamp="0000:001"
    t.lifetime=function(h)
        if h==player then return playerStamp end
        return read(h)
    end
    mode="0012:001"
    local ticket=n.allocate(1)[1]
    n.results[1]={2,a}
    equal("bound",true,t:poll(ticket))
    equal("stable",true,t:write(ticket,n.apply))
    mode="0012:002"
    equal("same-handle-new-ped",false,t:write(ticket,n.apply))
    mode="0012:001"
    equal("never-revive",false,t:write(ticket,n.apply))
    equal("one-write",1,n.writes)
    local m,u=harness(populated())
    u.lifetime=t.lifetime
    local other=m.allocate(1)[1]
    m.results[1]={2,b}
    equal("second-bound",true,u:poll(other))
    playerStamp="0000:002"
    equal("same-player-handle-new-generation",false,u:write(other,m.apply))
    equal("no-stale-write",0,m.writes)
end)

test("generation-probe",function()
    local owner=probeFixture("ok")
    local function reader(h)
        if h==player then return "0000:001" end
        if owner.targets[h] then return nil,"missing" end
        return "0001:001"
    end
    local receive
    owner.events={emit=function(name,hint)
        assert(name=="kuku.lifetime.v1.sample")
        receive(hint)
    end}
    runOwnershipProbe(owner,true,false,reader,true)
    local function reloadWitness()
        local w=probeFixture("ok")
        w.native=owner.native
        w.events={on=function(_,fn) receive=fn end}
        runWitness(w,{new=function() return reader end})
        return w
    end
    local first=reloadWitness()
    for _=1,100 do owner.tick(0.033) first.tick() end
    equal("observer-a","[KukuWitness A] verified 0001:001 tick=60",first.logs[#first.logs])
    first.unload("reload")
    local second=reloadWitness()
    for _=1,100 do owner.tick(0.033) second.tick() end
    equal("observer-b","[KukuWitness A] verified 0001:001 tick=60",second.logs[#second.logs])
    equal("alive",0,owner.deleted)
    for _=1,200 do owner.tick(0.033) second.tick() end
    equal("observer-revoked",true,second.logs[#second.logs]:find("absent after",1,true)~=nil)
    equal("owner-retired",1,owner.deleted)
    equal("one-request",1,owner.submitted)
    for _,mode in ipairs({"ok","lost","same-slot","same-token","no-player-token"}) do
        local f=probeFixture("ok")
        local function read(h)
            if h==player then return if mode=="no-player-token" then nil else "0000:001" end
            if f.targets[h] then return nil,"missing" end
            if mode=="lost" and f.freed>=2 then return "0001:002" end
            if mode=="same-slot" then return "0001:001" end
            local index=h:byte()-97
            local gen=if index<2 or mode=="same-token" then 1 else 2
            return string.format("%04X:%03X",index%2+1,gen)
        end
        runOwnershipProbe(f,true,true,read)
        for _=1,60 do f.tick(0.033) end
        equal("no-early-delete",0,f.deleted)
        for _=1,180 do f.tick(0.033) end
        f.unload("reload")
        equal(mode.."-released",f.submitted,f.freed)
        equal(mode.."-deletes",if mode=="ok" then 4 elseif mode=="same-token" then 2 else 0,f.deleted)
        if mode=="ok" then
            equal("two-batches",2,f.streams)
            equal("reuse",true,table.concat(f.logs," "):find("retired=4 absentTicks=5 reused=true",1,true)~=nil)
        end
    end
end)

test("stream-probe",function()
    for mode,expected in pairs({ok="loaded",invalid="invalid model",missing="request unavailable",timeout="timeout"}) do
        local f=probeFixture(mode)
        runStreamProbe(f,function() return {player_coords=function() return true,10,20,4 end} end)
        for _=1,100 do f.tick(0.25) end
        f.unload("reload")
        equal(mode.."-result","[Kuku09 v2] "..expected,f.logs[#f.logs])
        equal(mode.."-released",if mode=="ok" or mode=="timeout" then 1 else 0,f.streams)
        equal(mode.."-no-spawn",0,f.submitted)
    end
end)

test("tracked-probe",function()
    local w=populated()
    local function checkProbe(n,expected)
        local tick,last,calls
        calls=0
        n.call=function() calls+=1 error("probe attempted native call") end
        runTrackedProbe({native=n,on_tick=function(fn) tick=fn end,log=function(s) last=s end})
        for _=1,601 do tick() end
        equal("probe-log","[KukuTracked v1] "..expected,last)
        equal("resolve-only",0,calls)
    end
    checkProbe(harness(w),"resolved 10/10 names only")
    checkProbe(harness(w,{missing="VISE::_CREATE_RESULT"}),"resolved 9/10 names only")
    checkProbe({available=function() return false end},"native bridge unavailable")
end)
end

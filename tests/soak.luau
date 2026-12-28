-- A separate offline process uses real VISE storage, one measured callback per tick.
local Samples=require("@/samples")
local M=require("@/members")
local F=require("@/factions")
local T=require("@/territories")
local C=require("@/conflicts")
local D=require("@/decisions")
local E=require("@/events")
local S=require("@/slots")
local controller=UI.new(world,Host.new({isPlaying=function() return true end}))
local now=vise.perf.now_ms
local slots=S.new(vise.storage,nil,now)
controller.slots=slots
local round,samples,released,leaves,peak,writeMax=0,{},0,0,0,0
local id,area=Samples.faction.id,Samples.area.id
local function flush()
    assert(slots:flush())
    peak=math.max(peak,slots.metrics.nodes)
    writeMax=math.max(writeMax,slots.metrics.writeMs)
end
vise.on_tick(function()
    round+=1
    if round==1 then
        assert(slots:create("Soak"))
        controller.world=slots.world
        controller.view=slots.world.state
        return
    end
    local w=slots.world
    if round==2 then assert(w:apply(F.command(w.state,"save",id,{draft=Samples.faction})))
    elseif round==3 then assert(w:apply(T.command(w.state,Samples.area)))
    elseif round==4 then assert(w:apply(M.command(w.state,"member-patch",area,{patch=Samples.patch})))
    elseif round==5 then assert(w:reconcileNext())
    elseif round==6 then
        assert(w:apply(D.command(w.state,id,"configure",{policy=Samples.policy,catalog={routine_activity=Samples.event}})))
    elseif round==7 then
        local p=table.clone(Samples.conflict)
        p.durationSeconds={3600,3600}
        assert(w:apply(C.command(w.state,"war","start",{profile=p,area=area,
            factions={id,"tideworks"},members={"member_5","member_6"}})))
    elseif round==8 then flush()
    elseif round<=248 then
        local i=round-8
        local before=w.state.counters.retiredRequest or 0
        local start=now()
        if i%20==8 then assert(w:apply(C.command(w.state,"war","return"))) end
        if i%20==9 then
            assert(w.state.conflictCursors.war.mode=="restoring")
            assert(w:apply(C.command(w.state,"war","leave")))
            leaves+=1
        end
        controller:tick(1)
        table.insert(samples,now()-start)
        released+=(w.state.counters.retiredRequest or 0)-before
        assert(#controller.host.diagnostics==0,controller.host.diagnostics[1])
        E.validate(w.state)
        if slots.metrics then
            peak=math.max(peak,slots.metrics.nodes)
            writeMax=math.max(writeMax,slots.metrics.writeMs)
        end
    elseif round==249 then
        flush()
        table.sort(samples)
        local d=w.state.pendingDecisions[id]
        assert(released>=3 and leaves==12 and #samples==240)
        vise.log(string.format("SOAK %d %.5f %.5f %.5f %d %d %d %d %.5f",#samples,samples[120],
            samples[228],samples[240],d.maxAgeMs,released,leaves,peak,writeMax))
    end
end)

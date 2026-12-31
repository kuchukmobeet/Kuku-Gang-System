local Factions = require("@/factions")
local Territories = require("@/territories")
local Members = require("@/members")
local D = require("@/decisions")
local Events = require("@/events")
local Conflicts = require("@/conflicts")
local pass, reading = 0, false
local s = app.slots
local initial, observed, receipt

local function write()
    assert(s:flush())
    local m = s.metrics
    vise.log("WRITE " .. s.sequence .. " " .. m.writeMs .. " " .. m.nodes .. " " .. m.bytes)
end

vise.on_tick(function()
    pass += 1
    if pass == 1 then
        reading = s.worlds.world_1 == true
        if reading then
            assert(s:open("world_1"))
            local state = s.world.state
            assert(s.sequence == 3 and state.counters.member == 6 and state.clock.carryMs == 0.25)
            assert(s.claims.member_6 == "patrol" and s.world.physicalBlocked)
            assert(s.claims.member_1 == "event_0001" and state.conflictCursors.war.mode == "offscreen")
            assert(state.pendingDecisions[HARBOR.id].trace.score == .866667)
            vise.log("RECOVER " .. state.worldRevision .. " " .. state.clock.worldTimeMs)
            vise.log("COLD recovered")
        else
            assert(s:create("Harbor"))
        end
        return
    end
    if reading then return end
    local world = s.world
    if pass == 2 then
        assert(world:apply(Factions.command(world.state, "save", HARBOR.id, {draft = HARBOR})))
    elseif pass == 3 then
        assert(world:apply(Territories.command(world.state, COURTYARD)))
    elseif pass == 4 then
        write()
    elseif pass == 5 then
        assert(world:apply(Members.command(world.state, "member-patch", COURTYARD.id, {patch = PATCHES})))
    elseif pass == 6 then
        assert(world:reconcileNext())
    elseif pass == 7 then
        world:advance(120,true)
        assert(world:apply(D.command(world.state,HARBOR.id,"configure",
            {policy=POLICY,catalog={routine_activity=ROUTINE}})))
    elseif pass == 8 then
        assert(world:apply(D.command(world.state,HARBOR.id,"observe",{observations={
            scheduleFit={source="schedule",value=.8,confidence=1,at=120000,expires=180000}}})))
    elseif pass == 9 then
        assert(D.pump(world,1)==1,s.status)
    elseif pass == 10 then
        assert(Events.pump(world,1)==1,s.status)
    elseif pass == 11 then
        assert(world:apply(Conflicts.command(world.state,"war","start",{profile=STANDARD,area=COURTYARD.id,
            factions={HARBOR.id,"tideworks"},members={"member_3","member_4"}})))
    elseif pass == 12 then
        write()
    elseif pass == 13 then
        assert(world:apply(Members.command(world.state, "claim", COURTYARD.id,
            {members = {"member_5", "member_6"}, claim = "patrol"})))
        world:advance(1, true)
        world:advance(0.00025, true)
    elseif pass == 14 then
        write()
        vise.log("COLD written")
    elseif pass == 15 then
        -- Same storage size and event state as the following cold process.
        -- Only lifecycle evidence is synthetic. The saved file stays intact.
        initial=world.state.sessionId
        local tracker=require("@/tracked_peds").new(world,require("@/placement").new(2),{})
        observed={process={},instance={},story="test",generation=1,frame=1,loading=false,ready=true,fresh=true}
        assert(s:watchTransition(tracker,{
            sample=function() return observed end,
            retirement=function() return receipt end,
        }))
        receipt={process=observed.process,retired=observed.instance,successor={},entitiesGone=true,requestsGone=true}
        observed.instance=receipt.successor
    elseif pass == 16 then
        assert(s.suspended and world.state.sessionId==initial)
    elseif pass == 17 then
        assert(s.suspended and s.status=="settling")
        observed.frame+=1
    elseif pass == 18 then
        assert(not s.suspended and s.status=="recovered",s.status)
        assert(initial~=world.state.sessionId and s.sequence==3 and not s:isDirty())
        assert(world.state.eventClaims.instances.event_0001.state=="running")
        assert(world.state.conflictCursors.war.mode=="offscreen")
        assert(world.state.clock.worldTimeMs==121000 and s.claims.member_6=="patrol")
        -- End this trial at publication. Subsequent host ticks would run
        -- the normal event pumps and eventually write a newer checkpoint.
        assert(s.accepted==3)
        s:suspend()
        vise.log("COLD reconciled")
    end
end)

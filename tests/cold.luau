local Factions = require("@/factions")
local Territories = require("@/territories")
local Members = require("@/members")
local pass, reading = 0, false
local s = app.slots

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
        write()
    elseif pass == 8 then
        assert(world:apply(Members.command(world.state, "claim", COURTYARD.id,
            {members = {"member_5", "member_6"}, claim = "patrol"})))
        world:advance(1, true)
        world:advance(0.00025, true)
    elseif pass == 9 then
        write()
        vise.log("COLD written")
    end
end)

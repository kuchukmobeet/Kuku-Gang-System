-- Temporary VISE diagnostic. Nonviolent walking only.
-- Runs once after a valid player has been present for 12 seconds.
local Director = require("npc_director").Director
local Nav = require("world_nav")
local cast = Director.new()
local phase = "waiting"
local elapsed = 0
local sample = 0
local remote = nil
local nearPoint = nil
local baseline = nil
local distant = nil
local focusOwned = false
local sceneOwned = false
local finished = false

local function log(s)
    vise.log("[KukuStreamProbe] " .. tostring(s))
end

local function call(name, sig, ...)
    local ok, value = pcall(vise.native.call, name, sig, ...)
    if not ok then
        log(name .. " error " .. tostring(value))
        return nil
    end
    return value
end

local function exists(p)
    return p ~= nil and vise.native.handle_valid(p)
        and call("ENTITY::DOES_ENTITY_EXIST", "h->b", p) == true
end

local function coords(p)
    if not exists(p) then return nil end
    local ok, x, y, z = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", p, true)
    if ok then return {x, y, z} end
    return nil
end

local function navLoaded(p)
    return call("PATH::IS_NAVMESH_LOADED_IN_AREA", "v3,v3->b",
        p[1]-8, p[2]-8, p[3]-5, p[1]+8, p[2]+8, p[3]+5)
end

local function releaseScene()
    if sceneOwned then
        call("STREAMING::LOAD_SCENE_STOP", "->")
        sceneOwned = false
    end
    if focusOwned then
        call("STREAMING::CLEAR_FOCUS", "->")
        focusOwned = false
    end
end

local function finish()
    if finished then return end
    finished = true
    releaseScene()
    cast:cleanup("delete")
    log("finished; owned entities and scene released")
end

vise.on_unload(function(reason)
    if reason ~= "shutdown" then finish() end
end)

local function candidates(x, y, z)
    local out = buffer.create(16)
    local found = call("PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,b->b",
        x, y, z, 2, true, true, out, false, false, false, false)
    if found == true then
        local ped = buffer.readstring(out, 0, 16)
        if exists(ped) then return {ped} end
    end
    return {}
end

local function spawn(p, label, ready)
    cast:spawn_async({
        model = "a_m_y_skater_01", x = p[1], y = p[2], z = p[3],
        snap_ground = false, timeout_ms = 3500, async_candidates = candidates,
        behavior = "wander", wander_radius = 5,
    }, function(ped, err)
        log(label .. " spawn " .. (ped and "found" or ("failed " .. tostring(err))))
        ready(ped)
    end)
end

local function transition(nextPhase)
    phase, elapsed, sample = nextPhase, 0, 0
    log("phase " .. phase)
end

local function samplePed(label, ped)
    local c = coords(ped)
    log(label .. " t=" .. string.format("%.1f", elapsed) .. " pos="
        .. (c and string.format("%.2f,%.2f,%.2f", c[1], c[2], c[3]) or "missing"))
end

local function remoteSpawn(nextPhase)
    transition(nextPhase)
    spawn(remote, "remote", function(ped) distant = ped end)
end

vise.on_tick(function(dt)
    if finished or not vise.native.available() then return end
    local ok, err = pcall(function()
        cast:tick(dt)
        elapsed += math.max(0, math.min(dt, 0.5))
        sample += dt
        if phase == "waiting" then
            local valid, x, y, z = Nav.player_coords()
            if not valid or (x == 0 and y == 0 and z == 0) then elapsed = 0; return end
            if elapsed < 12 then return end
            local gz, exact = Nav.resolve_ground_z(x+12, y, z, z)
            local rz, rexact = Nav.resolve_ground_z(x+2000, y, z, z)
            remote = {x+2000, y, rz}
            nearPoint = {x, y, z}
            log("baseline ground exact=" .. tostring(exact) .. " remote ground exact=" .. tostring(rexact))
            log("player nav=" .. tostring(navLoaded(nearPoint)))
            log("remote point " .. string.format("%.1f,%.1f,%.1f", remote[1], remote[2], remote[3])
                .. " nav=" .. tostring(navLoaded(remote)))
            transition("baseline_spawn")
            spawn({x+12, y, gz}, "baseline", function(ped) baseline = ped end)
        elseif phase == "baseline_spawn" then
            if baseline then transition("baseline_observe")
            elseif elapsed > 5 then transition("focus_check") end
        elseif phase == "baseline_observe" then
            if sample >= 2 then sample = 0; samplePed("baseline", baseline) end
            if elapsed >= 8 then
                if not navLoaded(remote) then
                    log("remote spawn skipped: navmesh not confirmed loaded")
                    transition("focus_check")
                else
                    remoteSpawn("remote_observe")
                end
            end
        elseif phase == "remote_observe" then
            if sample >= 2 then sample = 0; samplePed("remote", distant) end
            if elapsed >= 8 then
                log("remote nav=" .. tostring(navLoaded(remote)))
                finish()
            end
        elseif phase == "focus_check" then
            if call("STREAMING::_IS_FOCUS_SET", "->b") ~= false
                or call("STREAMING::IS_LOAD_SCENE_ACTIVE", "->b") ~= false then
                log("focus test skipped: existing or unknown streaming state")
                finish()
                return
            end
            if call("STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS", "->b") ~= false then
                log("focus test skipped: player switch state")
                finish()
                return
            end
            local focusOk, focusErr = pcall(vise.native.call, "STREAMING::SET_FOCUS_POS_AND_VEL", "v3,v3->", remote[1], remote[2], remote[3], 0, 0, 0)
            if not focusOk then log("focus set failed " .. tostring(focusErr)); finish(); return end
            focusOwned = true
            if call("STREAMING::_IS_FOCUS_SET", "->b") ~= true then log("focus not confirmed"); finish(); return end
            sceneOwned = call("STREAMING::LOAD_SCENE_START_SPHERE", "v3,f32,i32->b",
                remote[1], remote[2], remote[3], 30, 0) == true
            transition("focus_wait")
        elseif phase == "focus_wait" then
            if sample >= 2 then
                sample = 0
                log("focus t=" .. tostring(elapsed) .. " sceneLoaded="
                    .. tostring(call("STREAMING::IS_LOAD_SCENE_LOADED", "->b"))
                    .. " remoteNav=" .. tostring(navLoaded(remote))
                    .. " playerNav=" .. tostring(navLoaded(nearPoint)))
            end
            if elapsed >= 8 then
                if navLoaded(remote) == true then remoteSpawn("focused_observe")
                else log("remote nav still unavailable"); finish() end
            end
        elseif phase == "focused_observe" then
            if sample >= 2 then sample = 0; samplePed("focused remote", distant) end
            if elapsed >= 8 then finish() end
        end
    end)
    if not ok then log("probe error " .. tostring(err)); pcall(finish) end
end)

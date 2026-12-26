-- Read-only entity observation. Temporarily redirects streaming, then restores it.
local Nav = require("world_nav")
local elapsed, stage, nextSample = 0, "wait", 0
local focus, scene, done = false, false, false
local origin, remote, observed = nil, nil, nil
local function log(s) vise.log("[KukuStreamObserve] " .. tostring(s)) end
local function native(n, sig, ...)
    local ok, v = pcall(vise.native.call, n, sig, ...)
    if not ok then log(n .. " error " .. tostring(v)); return nil end
    return v
end
local function release()
    if scene then native("STREAMING::LOAD_SCENE_STOP", "->"); scene = false end
    if focus then native("STREAMING::CLEAR_FOCUS", "->"); focus = false end
end
local function finish()
    release()
    done = true
    log("finished")
end
vise.on_unload(function(reason) if reason ~= "shutdown" and not done then finish() end end)
local function nav(p)
    return native("PATH::IS_NAVMESH_LOADED_IN_AREA", "v3,v3->b",
        p[1]-8,p[2]-8,p[3]-5,p[1]+8,p[2]+8,p[3]+5)
end
local function closest(p)
    local out = buffer.create(16)
    local found = native("PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,b->b",
        p[1],p[2],p[3],40,true,true,out,true,true,true,true)
    if found == true then
        local h = buffer.readstring(out,0,16)
        local player = native("PLAYER::PLAYER_PED_ID", "->h")
        if vise.native.handle_valid(h) and h ~= player then return h end
    end
    return nil
end
local function position(h)
    if not h or not vise.native.handle_valid(h)
        or native("ENTITY::DOES_ENTITY_EXIST","h->b",h) ~= true then return "missing" end
    local ok,x,y,z = pcall(vise.native.call,"ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)
    if not ok then return "unknown" end
    return string.format("%.2f,%.2f,%.2f",x,y,z)
end
vise.on_tick(function(dt)
    if done or not vise.native.available() then return end
    local ok, err = pcall(function()
        elapsed += math.max(0, math.min(dt,0.5))
        if stage == "wait" then
            local valid,x,y,z = Nav.player_coords()
            if not valid or (x == 0 and y == 0 and z == 0) then elapsed = 0; return end
            if elapsed < 10 then return end
            origin = {x,y,z}
            remote = {x+2000,y,z}
            observed = closest(origin)
            log("baseline playerNav=" .. tostring(nav(origin)) .. " remoteNav=" .. tostring(nav(remote))
                .. " npc=" .. position(observed))
            stage, elapsed, nextSample = "baseline", 0, 0
        elseif stage == "baseline" then
            if elapsed >= nextSample then
                log("baseline t=" .. string.format("%.1f",elapsed) .. " npc=" .. position(observed))
                nextSample = elapsed + 2
            end
            if elapsed >= 5 then
                if native("STREAMING::_IS_FOCUS_SET","->b") ~= false
                    or native("STREAMING::IS_LOAD_SCENE_ACTIVE","->b") ~= false
                    or native("STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS","->b") ~= false then
                    log("skipped focus: streaming state busy or unknown"); finish(); return
                end
                local setOk = pcall(vise.native.call,"STREAMING::SET_FOCUS_POS_AND_VEL","v3,v3->",
                    remote[1],remote[2],remote[3],0,0,0)
                if not setOk then finish(); return end
                focus = true
                if native("STREAMING::_IS_FOCUS_SET","->b") ~= true then finish(); return end
                scene = native("STREAMING::LOAD_SCENE_START_SPHERE","v3,f32,i32->b",
                    remote[1],remote[2],remote[3],30,0) == true
                stage, elapsed, nextSample = "focus", 0, 0
            end
        elseif stage == "focus" then
            if elapsed >= nextSample then
                log("focus t=" .. string.format("%.1f",elapsed) .. " playerNav=" .. tostring(nav(origin))
                    .. " remoteNav=" .. tostring(nav(remote)) .. " originalNpc=" .. position(observed))
                nextSample = elapsed + 2
            end
            if elapsed >= 6 then
                log("remote closest npc=" .. position(closest(remote)))
                release()
                stage, elapsed = "restore", 0
            end
        elseif stage == "restore" and elapsed >= 3 then
            log("restored playerNav=" .. tostring(nav(origin)) .. " remoteNav=" .. tostring(nav(remote))
                .. " originalNpc=" .. position(observed))
            finish()
        end
    end)
    if not ok then log("error " .. tostring(err)); pcall(finish) end
end)

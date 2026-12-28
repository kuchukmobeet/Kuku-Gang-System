-- Temporary story-mode probe. No entity creation, movement, mutation or save API.
local Nav = require("world_nav")
local model = "0xFD8BE3600D59CC8B" -- VISE 1.2.0 catalog, a_m_m_aa_touristhigh_mixed_mixed_high_00
local native = vise.native.call
local elapsed, started, held, done, samples = 0,nil,false,false,0
local function log(text) vise.log("[Kuku09 v2] " .. text) end
local function finish(reason)
    if held then
        local ok = pcall(native,"STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED","u64->",model)
        log("release-call=" .. tostring(ok))
        held=false
    end
    done=true
    log(reason)
end
vise.on_unload(function(reason)
    if held and reason~="shutdown" then finish("cancelled") end
end)
vise.on_tick(function(dt)
    if done or not vise.native.available() then return end
    elapsed+=math.clamp(dt,0,0.25)
    if started then
        local ok,loaded=pcall(native,"STREAMING::HAS_MODEL_LOADED","u64->b",model)
        if not ok then finish("poll unavailable")
        elseif loaded==true then finish("loaded")
        elseif loaded~=false then finish("poll unknown")
        elseif elapsed-started>=10 then finish("timeout") end
        return
    end
    if elapsed<5 then return end
    local ok,x,y,z=Nav.player_coords()
    if not ok or (x==0 and y==0 and z==0) then elapsed=0 return end
    local ground,normal=buffer.create(4),buffer.create(16)
    local query,hit=pcall(native,"MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD","v3,buf,buf->b",x,y,z+2,ground,normal)
    local nav,ready=pcall(native,"PATH::IS_NAVMESH_LOADED_IN_AREA","v3,v3->b",x-4,y-4,z-3,x+4,y+4,z+3)
    local clock,paused=pcall(native,"CLOCK::_IS_CLOCK_PAUSED","->b")
    local height=if query and hit then "exact "..tostring(buffer.readf32(ground,0)) else "unknown"
    log(string.format("player %.2f %.2f %.2f ground %s nav %s clockPaused %s",x,y,z,height,
        if nav then tostring(ready) else "unknown",if clock then tostring(paused) else "unknown"))
    elapsed=0
    samples+=1
    if samples<2 then return end
    local known,valid=pcall(native,"STREAMING::IS_MODEL_VALID","u64->b",model)
    if not known then finish("validation unavailable") return end
    if valid==false then finish("invalid model") return end
    if valid~=true then finish("validation unknown") return end
    local checked,ped=pcall(native,"STREAMING::IS_MODEL_A_PED","u64->b",model)
    if not checked or ped~=true then finish("unverified ped model") return end
    log("requesting "..model)
    local issued=pcall(native,"STREAMING::REQUEST_MODEL","u64->",model)
    if not issued then finish("request unavailable") return end
    started,held=elapsed,true
end)
log("registered")

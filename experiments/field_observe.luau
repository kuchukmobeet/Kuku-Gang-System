-- Temporary 09.02 story-mode observer. No streaming, input or entity operations.
local tick, previous, samples = 0, nil, 0
local function read(name, signature, ...)
    local ok, x, y, z = pcall(vise.native.call, name, signature, ...)
    if ok then return x, y, z end
end
local function value(flag)
    return if type(flag) == "boolean" then tostring(flag) else "unknown"
end
vise.on_tick(function()
    if tick >= 3600 or not vise.native.available() then return end
    tick += 1
    local flags = value(read("CLOCK::_IS_CLOCK_PAUSED", "->b")) .. "/" ..
        value(read("MISC::_GET_PAUSE_STATE_FLAGS", "->b"))
    if previous == flags and tick % 120 ~= 0 then return end
    previous = flags
    local timer = read("MISC::GET_GAME_TIMER", "->i32")
    local msg = "[KukuField1] tick=" .. tick .. " ms=" .. tostring(timer) .. " pause=" .. flags
    local p = read("PLAYER::PLAYER_PED_ID", "->h")
    if type(p) ~= "string" or #p ~= 16 or not vise.native.handle_valid(p)
        or read("ENTITY::DOES_ENTITY_EXIST", "h->b", p) ~= true
        or read("PED::IS_PED_A_PLAYER", "h->b", p) ~= true then
        vise.log(msg .. " player=unknown")
        return
    end
    local x, y, z = read("ENTITY::GET_ENTITY_COORDS", "h,b->v3", p, true)
    if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number"
        or not (math.abs(x)<32760 and math.abs(y)<32760 and math.abs(z)<2600) or (x==0 and y==0) then
        vise.log(msg .. " position=unknown")
        return
    end
    local height = buffer.create(4)
    local hit = read("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD","v3,buf,buf->b",x,y,z+2,height,buffer.create(16))
    local nav = read("PATH::IS_NAVMESH_LOADED_IN_AREA","v3,v3->b",x-4,y-4,z-3,x+4,y+4,z+3)
    local ground = if hit == true then string.format("exact=%.3f",buffer.readf32(height,0))
        elseif hit == false then string.format("fallback=%.3f",z) else "unknown"
    samples += 1
    vise.log(string.format("%s position=%.2f,%.2f,%.2f ground=%s nav=%s",msg,x,y,z,ground,value(nav)))
end)
vise.on_unload(function() vise.log("[KukuField1] end samples="..samples) end)
vise.log("[KukuField1] registered")

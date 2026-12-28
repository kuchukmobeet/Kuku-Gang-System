-- Standalone VISE script. It only resolves names, even on supported hosts.
-- No lifecycle requests, polling other callers' IDs or accessing game entities.
local required = {
    {"VISE::_CREATE_PED_TRACKED","0x5649534554525031"},
    {"VISE::_CREATE_RESULT","0x5649534554525231"},
    {"VISE::_CREATE_RELEASE","0x5649534554525831"},
    {"PLAYER::PLAYER_PED_ID"},
    {"ENTITY::DOES_ENTITY_EXIST"},
    {"ENTITY::IS_ENTITY_A_PED"},
    {"PED::IS_PED_A_PLAYER"},
    {"ENTITY::GET_ENTITY_MODEL"},
    {"ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT"},
    {"STREAMING::HAS_MODEL_LOADED"},
}
local ticks,done=0,false
local function log(s) vise.log("[KukuTracked v1] "..s) end
log("loaded")
vise.on_tick(function()
    if done then return end
    ticks+=1
    local api=vise.native
    local ok,ready=pcall(function() return api.available() end)
    if not ok or ready~=true then
        if ticks>=600 then done=true log("native bridge unavailable") end
        return
    end
    done=true
    local count=0
    for _,spec in ipairs(required) do
        local resolved,value=pcall(api.resolve,spec[1])
        if resolved and type(value)=="string" and #value==18 and value:match("^0x%x+$")
            and value~="0x0000000000000000" and (spec[2]==nil or value==spec[2]) then
            count+=1
        else
            log("missing or mismatched "..spec[1])
        end
    end
    log("resolved "..count.."/"..#required.." names only")
end)

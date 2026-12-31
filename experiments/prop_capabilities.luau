-- Name resolution only. No object calls, enumeration, save reads or writes.
local done=false
vise.on_tick(function()
    if done or not vise.native.available() then return end
    done=true
    local function log(s) vise.log("[KukuPropAPI] "..s) end
    local resolved=0
    local names={
        "VISE::_CREATE_OBJECT_TRACKED","VISE::_CREATE_RESULT","VISE::_CREATE_RELEASE",
        "ENTITY::IS_ENTITY_AN_OBJECT","ENTITY::DOES_ENTITY_EXIST","ENTITY::GET_ENTITY_MODEL",
        "ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT","ENTITY::ATTACH_ENTITY_TO_ENTITY",
        "ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","ENTITY::GET_ENTITY_ATTACHED_TO",
        "ENTITY::DETACH_ENTITY","OBJECT::DELETE_OBJECT","OBJECT::GET_CLOSEST_OBJECT_OF_TYPE",
        "TASK::_GET_SCENARIO_POINT_PED_IS_USING","TASK::_GET_SCENARIO_TYPE_OF_POINT_PED_IS_USING",
    }
    for _,name in ipairs(names) do
        local ok,id=pcall(vise.native.resolve,name)
        if ok and type(id)=="string" and id:match("^0x%x+$") and #id==18 and id~="0x0000000000000000" then
            resolved+=1
            log(name.." "..id)
        else log(name.." unavailable") end
    end
    log("resolved="..resolved.."/"..#names.." save_get exposed="
        ..tostring(vise.gameui~=nil and type(vise.gameui.save_get)=="function"))
end)

-- One read-only sample. Never bind or change any observed ped.
local call=vise.native.call
local function log(s) vise.log("[KukuModels v1] "..s) end
local function query(...)
    local ok,v=pcall(call,...)
    return if ok then tostring(v) else "unknown"
end
local function inspect(h)
    local model=call("ENTITY::GET_ENTITY_MODEL","h->u64",h)
    log("model="..tostring(model).." player="..query("PED::IS_PED_A_PLAYER","h->b",h)
        .." human="..query("PED::IS_PED_HUMAN","h->b",h)
        .." vehicle="..query("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",h,false,false,false)
        .." owner="..query("ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT","h->b",h)
        .." valid="..query("STREAMING::IS_MODEL_VALID","u64->b",model)
        .." ped="..query("STREAMING::IS_MODEL_A_PED","u64->b",model)
        .." loaded="..query("STREAMING::HAS_MODEL_LOADED","u64->b",model))
end
local done=false
vise.on_tick(function()
    if done or not vise.native.available() then return end
    done=true
    local p=call("PLAYER::PLAYER_PED_ID","->h")
    if not vise.native.handle_valid(p) then return log("no player") end
    inspect(p)
    for _,id in ipairs({"0xFD8BE3600D59CC8B","0x58F87C69C353258B","0x5CAAD4E2E9561012"}) do
        log("catalog="..id.." valid="..query("STREAMING::IS_MODEL_VALID","u64->b",id)
            .." ped="..query("STREAMING::IS_MODEL_A_PED","u64->b",id)
            .." loaded="..query("STREAMING::HAS_MODEL_LOADED","u64->b",id))
    end
    local x,y,z=call("ENTITY::GET_ENTITY_COORDS","h,b->v3",p,true)
    local seen={[p]=true}
    for _,offset in ipairs({{0,0},{20,0},{-20,0},{0,20},{0,-20}}) do
        local out=buffer.create(16)
        if call("PED::GET_CLOSEST_PED","v3,f32,b,b,buf,b,b,b,b->b",x+offset[1],y+offset[2],z,40,true,true,out,true,true,true,true)==true then
            local h=buffer.readstring(out,0,16)
            if not seen[h] and vise.native.handle_valid(h) and call("ENTITY::DOES_ENTITY_EXIST","h->b",h)==true then
                seen[h]=true
                inspect(h)
            end
        end
    end
    log("complete")
end)

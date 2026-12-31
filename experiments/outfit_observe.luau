-- 09.09-11 isolated resource test. Read an existing non-player's appearance
-- once. Neither the player nor the observed ped is ever dressed or modified.
local api=vise.native
local call=api.call
local tick,ended,collection,request,appearance,items,started=0,false,nil,nil,nil,nil,nil
local function log(s) vise.log("[KukuLook2] "..s) end
local function handle(h) return type(h)=="string" and #h==16 and h~=string.rep("\0",16) end
local function finish(reason)
    if ended then return end
    ended=true
    -- The appearance handle belongs to the collection. Only release the
    -- collection and the separate model outfit request that we opened.
    local c,r="none","none"
    if collection then c=tostring((pcall(call,"MISC::_RELEASE_OUTFIT_COLLECTION","u32->",collection))) end
    if request then r=tostring((pcall(call,"MISC::_RELEASE_OUTFIT_REQUEST","h->",request))) end
    log("end "..reason.." tick="..tick.." releaseCalls collection="..c.." request="..r)
end
local function list()
    local all={}
    for i=0,127 do
        local item=call("VISE::_GET_OUTFIT_COLLECTION_ITEM","i32,i32->u64",collection,i)
        if item=="0x0000000000000000" then return all end
        if type(item)~="string" or #item~=18 then return nil end
        table.insert(all,item)
    end
    return nil
end
local function begin()
    local player=call("PLAYER::PLAYER_PED_ID","->h")
    if not handle(player) or not api.handle_valid(player)
        or call("PED::IS_PED_A_PLAYER","h->b",player)~=true then return end
    local count=call("VISE::_POOL_SNAPSHOT","i32->i32",0)
    if count<=0 then return end
    for i=0,math.min(count,8)-1 do
        local ped=call("VISE::_POOL_SNAPSHOT_AT","i32,i32->h",0,(tick*8+i)%count)
        if ped==player or not handle(ped) or not api.handle_valid(ped)
            or call("ENTITY::DOES_ENTITY_EXIST","h->b",ped)~=true
            or call("PED::IS_PED_A_PLAYER","h->b",ped)~=false
            or call("PED::IS_PED_HUMAN","h->b",ped)~=true
            or call("ENTITY::IS_ENTITY_DEAD","h->b",ped)~=false
            or call("PED::IS_PED_READY_TO_RENDER","h->b",ped)~=true then continue end
        local outfit=call("PED::_GET_EQUIPPED_OUTFIT_FOR_PED","h->u32",ped)
        local model=call("ENTITY::GET_ENTITY_MODEL","h->u64",ped)
        if type(outfit)~="number" or outfit==0 or outfit==4294967295 or type(model)~="string"
            or call("STREAMING::IS_MODEL_VALID","u64->b",model)~=true then continue end
        local hp=call("ENTITY::GET_ENTITY_HEALTH","h->i32",ped)
        local max=call("ENTITY::GET_ENTITY_MAX_HEALTH","h,b->i32",ped,false)
        local x,y,z=call("ENTITY::GET_ENTITY_COORDS","h,b->v3",ped,true)
        log(string.format("ambient %.2f,%.2f,%.2f model=%s outfit=0x%08X health=%d/%d",x,y,z,model,outfit,hp,max))
        local id=call("MISC::_REQUEST_OUTFIT_COLLECTION","->u32")
        if type(id)~="number" or id%65536==65535 then return finish("collection-refused") end
        collection=id
        if call("MISC::_COPY_PED_OUTFIT_TO_COLLECTION","h,u32->b",ped,id)~=true then return finish("copy-refused") end
        items=list()
        if not items or #items==0 then return finish("unreadable-items") end
        if call("VISE::_LOAD_OUTFIT_COLLECTION","u32->b",id)~=true then return finish("load-refused") end
        local req=call("VISE::_REQUEST_MODEL_OUTFIT","u64,u32->h",model,outfit)
        if not handle(req) then return finish("request-refused") end
        request,started=req,tick
        log("copied="..#items.." collection="..id.." requested tick="..tick)
        return
    end
end
local function step()
    tick+=1
    if tick>300 then return finish("timeout") end
    if not request then
        if tick>60 then return finish("no-sample") end
        return begin()
    end
    if not appearance then
        local a=call("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION","u32->h",collection)
        if handle(a) then appearance=a end
    end
    local loaded=call("MISC::_HAS_OUTFIT_REQUEST_LOADED","h->b",request)
    local ready=appearance and call("MISC::_HAS_OUTFIT_REQUEST_LOADED","h->b",appearance)
    if tick==started+1 or tick%60==0 then
        log("poll tick="..tick.." request="..tostring(loaded).." collection="..tostring(ready))
    end
    if loaded~=true or ready~=true then return end
    local after=list()
    if not after then return finish("unreadable-after") end
    local remaining,added,missing,shifted={},0,0,0
    for _,item in ipairs(items) do remaining[item]=(remaining[item] or 0)+1 end
    for i,item in ipairs(after) do
        if items[i]~=item then shifted+=1 end
        if (remaining[item] or 0)>0 then remaining[item]-=1 else added+=1 end
    end
    for _,count in pairs(remaining) do missing+=count end
    finish(string.format("both-ready count=%d shifted=%d missing=%d added=%d",#after,shifted,missing,added))
end
vise.on_tick(function()
    if ended or not api.available() then return end
    local ok,err=pcall(step)
    if not ok then finish("error "..tostring(err)) end
end)
vise.on_unload(function(reason) if reason~="shutdown" then finish("unload") end end)
log("registered")

-- A disposable observer. Receiving a hint confers no right to change a ped.
local label="A"
local read=Generation.new(vise.events)
local call=vise.native.call
local function log(msg) vise.log("[KukuWitness "..label.."] "..msg) end
local handle,token,count,done=nil,nil,0,false
vise.events.on("kuku.lifetime.v1.sample",function(s)
    if done or handle or type(s)~="string" or #s~=41 or s:sub(33,33)~=":" then return end
    local raw=s:sub(1,32)
    if not raw:match("^%x+$") then return end
    local h=raw:gsub("%x%x",function(b) return string.char(tonumber(b,16)) end)
    if not vise.native.handle_valid(h) then return end
    handle,token=h,s:sub(34)
end)
vise.on_tick(function()
    if done or not handle then return end
    local stamp,why=read(handle)
    local present=call("ENTITY::DOES_ENTITY_EXIST","h->b",handle)
    if not stamp and why=="missing" and present==false then
        done=true
        log("absent after "..count.." ticks")
        return
    end
    if stamp~=token or present~=true or call("ENTITY::IS_ENTITY_A_PED","h->b",handle)~=true
        or call("PED::IS_PED_A_PLAYER","h->b",handle)~=false
        or call("ENTITY::GET_ENTITY_MODEL","h->u64",handle)~="0xFD8BE3600D59CC8B" then
        done=true
        log("rejected")
        return
    end
    count+=1
    if count==1 or count==60 then log("verified "..stamp.." tick="..count) end
end)
vise.on_unload(function(reason) log("unload "..tostring(reason).." count="..count) end)
log("waiting")

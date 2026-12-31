-- Exercise the exact diagnostic sources in disposable VMs. Native responses
-- are synthetic. Any call outside the diagnostic allowlist fails the case.
test("menu-reader",function()
    local reply,mode
    local read=require("@/pause_reader").new({
        on=function(name,fn) assert(name=="kuku.pause.v1.reply") reply=fn end,
        emit=function(name,key)
            assert(name=="kuku.pause.v1.read" and #key==8)
            if mode=="none" then return end
            if mode=="error" then error("host unavailable") end
            if mode=="late" then reply("00000001:hidden:1") return end
            reply(key..":"..mode)
            if mode=="hidden:4" then reply(key..":visible:5") end
        end,
    })
    mode="visible:1"
    local value,epoch=read()
    equal("open","visible",value)
    equal("epoch",1,epoch)
    for _,failure in ipairs({"none","late","error","unknown:3","hidden:4","hidden:0","hidden:bad","hidden:9007199254740992"}) do
        mode=failure
        equal("no-permission-"..mode,"unknown",read())
    end
    mode="hidden:6"
    value,epoch=read()
    equal("fresh","hidden",value)
    equal("advanced",6,epoch)
end)

test("prop-capabilities",function()
    local callback,lines,lookups=nil,{},0
    require("@/probe_prop_capabilities")({
        on_tick=function(fn) callback=fn end,
        log=function(s) table.insert(lines,s) end,
        gameui={save_get=function() error("must not read save") end},
        native={available=function() return true end,resolve=function()
            lookups+=1
            if lookups==2 then return nil end
            return "0x123456789ABCDEF0"
        end},
    })
    callback()
    callback()
    equal("once",15,lookups)
    equal("log-budget",16,#lines)
    equal("unavailable",true,lines[16]:find("resolved=14/15 save_get exposed=true",1,true)~=nil)
end)

local function diagnostic(name)
    local p={calls={},lines={},frame=0,ms=1154224,items={},release=0,drop=0,issued=0}
    local player,ped,handle=string.rep("p",16),string.rep("n",16),string.rep("r",16)
    for i=1,42 do p.items[i]=string.format("0xF00000000000%04X",i) end
    local values={
        ["CLOCK::_IS_CLOCK_PAUSED"]=false, ["MISC::_GET_PAUSE_STATE_FLAGS"]=false,
        ["PLAYER::PLAYER_PED_ID"]=player, ["VISE::_POOL_SNAPSHOT"]=1, ["VISE::_POOL_SNAPSHOT_AT"]=ped,
        ["ENTITY::DOES_ENTITY_EXIST"]=true, ["PED::IS_PED_HUMAN"]=true,
        ["PED::IS_PED_READY_TO_RENDER"]=true, ["ENTITY::IS_ENTITY_DEAD"]=false,
        ["ENTITY::IS_ENTITY_IN_AIR"]=false, ["PED::IS_PED_IN_ANY_VEHICLE"]=false,
        ["PED::IS_PED_ON_FOOT"]=true, ["TASK::IS_PED_WALKING"]=true, ["ENTITY::GET_ENTITY_SPEED"]=1.25,
        ["PED::GET_CLOSEST_PED"]=false, ["PATH::IS_POINT_ON_ROAD"]=false, ["PATH::IS_NAVMESH_LOADED_IN_AREA"]=true,
        ["ENTITY::GET_ENTITY_MODEL"]="0xBF7AE364541B5534", ["PED::_GET_EQUIPPED_OUTFIT_FOR_PED"]=0xBFBDBC96,
        ["STREAMING::IS_MODEL_VALID"]=true, ["ENTITY::GET_ENTITY_HEALTH"]=150, ["ENTITY::GET_ENTITY_MAX_HEALTH"]=150,
        ["MISC::_REQUEST_OUTFIT_COLLECTION"]=3080258, ["MISC::_COPY_PED_OUTFIT_TO_COLLECTION"]=true,
        ["VISE::_LOAD_OUTFIT_COLLECTION"]=true, ["MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION"]=string.rep("c",16),
    }
    function p.call(key,sig,x,y,z,buf)
        p.calls[key]=(p.calls[key] or 0)+1
        if values[key]~=nil then return values[key] end
        if key=="MISC::GET_GAME_TIMER" then return p.ms end
        if key=="MISC::GET_FRAME_COUNT" then return p.frame end
        if key=="PED::IS_PED_A_PLAYER" then return x==player end
        if key=="ENTITY::GET_ENTITY_COORDS" then return -2352.713+(if x==player then 0 else p.frame*0.042),-5522.367,7.018 end
        if key=="MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD" then
            if z<0 then return false end
            buffer.writef32(buf,0,5.991)
            return true
        end
        if key=="VISE::_GET_OUTFIT_COLLECTION_ITEM" then return p.items[y+1] or "0x0000000000000000" end
        if key=="VISE::_REQUEST_MODEL_OUTFIT" then
            p.issued+=1
            return if p.refuse then string.rep("\0",16) else handle
        end
        if key=="MISC::_HAS_OUTFIT_REQUEST_LOADED" then return p.frame>=8 end
        if key=="MISC::_RELEASE_OUTFIT_REQUEST" and x==handle then p.release+=1 return end
        if key=="MISC::_RELEASE_OUTFIT_COLLECTION" and x==3080258 then p.drop+=1 return end
        p.unexpected=key
        error("unexpected call "..key)
    end
    function p.step(seconds)
        p.frame+=1
        p.ms+=if seconds==0.25 then 17 else 33
        p.tick(seconds or 0.033)
    end
    function p.contains(msg) return string.find(table.concat(p.lines,"\n"),msg,1,true)~=nil end
    function p.close()
        if p.unload then p.unload("removed") end
        equal("allowed-only",nil,p.unexpected)
    end
    require("@/probe_"..name)({
        native={available=function() return true end,handle_valid=function(h) return h==player or h==ped end,call=p.call},
        on_tick=function(fn) p.tick=fn end,on_unload=function(fn) p.unload=fn end,
        log=function(s) table.insert(p.lines,s) end,
    })
    return p
end

test("probe-field",function()
    local p=diagnostic("pause_gap")
    p.step()
    p.step(0.25)
    equal("clamped",true,p.contains("dt=0.2500"))
    equal("measured",true,p.contains("gameStep=17 frameStep=1"))
    p.close()
    p=diagnostic("walk_observe")
    for _=1,31 do p.step() end
    equal("miss",true,p.contains("fallback=7.018"))
    equal("walk",true,p.contains("observed"))
    p.close()
    p=diagnostic("placement_observe")
    p.step()
    equal("occupied",true,p.contains("reserved=0 shortfall=3 blocked=true"))
    equal("spaced",true,p.contains("reserved=3 shortfall=0"))
    equal("duplicates",true,p.contains("spacing=true"))
    equal("no-dispatch",true,p.contains("remaining=0 dispatched=0"))
    equal("complete",true,p.contains("end ok=true"))
    p.close()
end)

test("probe-outfit",function()
    for _,mode in ipairs({"normal","refused","unloaded"}) do
        local p=diagnostic("outfit_observe")
        p.refuse=mode=="refused"
        p.step()
        equal("readback",true,p.contains("health=150/150"))
        if mode=="normal" then
            local first=table.remove(p.items,1)
            table.insert(p.items,39,first)
            for _=2,9 do p.step() end
            equal("reordered",true,p.contains("count=42 shifted=39 missing=0 added=0"))
        end
        p.close()
        equal("one-collection",1,p.drop)
        equal("own-only",if p.refuse then 0 else 1,p.release)
    end
end)

test("probe-retry",function()
    local p=diagnostic("outfit_cancel")
    p.step()
    equal("pending",true,p.contains("first=pending"))
    equal("cancel",1,p.release)
    for _=2,10 do p.step() end
    equal("same-handle",true,p.contains("retry sameHandle=true oldPoll=stale"))
    equal("completed",true,p.contains("retry=ready"))
    p.close()
    equal("balanced",2,p.release)
    equal("requests",2,p.issued)
end)

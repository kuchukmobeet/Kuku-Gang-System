local run=require("@/prop_bundle")
local addresses={
    ["VISE::_CREATE_OBJECT_TRACKED"]="5649534554524F31",
    ["VISE::_CREATE_RESULT"]="5649534554525231",
    ["VISE::_CREATE_RELEASE"]="5649534554525831",
    ["ENTITY::IS_ENTITY_AN_OBJECT"]="5C8A0210F5D85AB9",
    ["ENTITY::DOES_ENTITY_EXIST"]="D1F0E9882BD42914",
    ["ENTITY::GET_ENTITY_MODEL"]="6DEF2C9A2589560C",
    ["ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT"]="341ECCCD9DD4E67F",
    ["ENTITY::ATTACH_ENTITY_TO_ENTITY"]="54F86920946442C7",
    ["ENTITY::IS_ENTITY_ATTACHED"]="40A63F48119529C5",
    ["ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY"]="6B68FAC1EAB5C3AD",
    ["ENTITY::DETACH_ENTITY"]="4071352C9B321629",
    ["OBJECT::DELETE_OBJECT"]="78DD3D9C6CE6EBD9",
}
return function(test,equal,setup,player,ped)
for _,mode in ipairs({"success","no-reader","duplicate","hash","no-model","foreign","swapped","stale","unknown","timeout","late","player-change","old-reader"}) do
    local function prepare()
        local off=setup()
        run(off,false)
        equal("no-tick",nil,off.tick)
        local f=setup()
        local obj,model=string.rep("O",16),"0x1234567890ABCDEF"
        local n=f.native
        local call,resolve=n.call,n.resolve
        local readers,playerReads={},0
        local issued,polls,releases,pins,unpins,deletes,absent,streams=0,0,0,0,0,0,0,0
        function f.events.on(name,fn)
            if not readers[name] then readers[name]={} end
            table.insert(readers[name],fn)
        end
        function f.events.emit(channel,key)
            local object=channel=="kuku.object.generation.v1.read"
            assert(object or channel=="kuku.generation.v1.read")
            local function answer(value)
                for _,fn in ipairs(readers[channel:gsub("read$","reply")]) do fn(value) end
            end
            if key=="ping-v1" then
                if object and mode=="no-reader" then return end
                if object and mode=="old-reader" then return answer("object-0.2.0") end
                answer(if object then "object-0.3.0" else "ped-0.3.0")
                if object and mode=="duplicate" then answer("object-0.3.0") end
                return
            end
            local h=string.rep(string.char(tonumber(key:sub(9,10),16)),16)
            if object then
                assert(h==obj)
                if deletes>0 then absent+=1 end
                answer(key..":"..(if deletes>0 then (if mode=="unknown" then "unknown" else "missing")
                    elseif mode=="stale" and releases>0 then "0007:004" else "0007:003"))
            else
                assert(h==player or h==ped)
                if h==player then playerReads+=1 end
                if mode=="player-change" and playerReads>45 then return answer(key..":0001:002") end
                answer(key..":"..(if f.targets[h] then "missing" elseif h==player then "0001:001" else "0002:001"))
            end
        end
        function n.resolve(k)
            if mode=="hash" and k=="ENTITY::DETACH_ENTITY" then return nil end
            if addresses[k] then return "0x"..addresses[k] end
            return resolve(k)
        end
        function f.mm3_64(value) assert(value=="prop_am_camera_action_01a") return model end
        function n.call(k,sig,h,...)
            if k=="VISE::_CREATE_OBJECT_TRACKED" then
                local x,y,z,dynamic=...
                assert(sig=="u64,v3,b->u32" and h==model and dynamic==false and x and y and z)
                issued+=1
                return 99
            elseif h==model then
                if k=="STREAMING::IS_MODEL_VALID" then return mode~="no-model" end
                if k=="STREAMING::IS_MODEL_A_PED" then return false end
                if k=="STREAMING::HAS_MODEL_LOADED" then return true end
                if k=="STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED" then streams+=1 return end
                assert(k=="STREAMING::REQUEST_MODEL")
                return
            elseif h==99 then
                if k=="VISE::_CREATE_RELEASE" then
                    assert(sig=="u32->b")
                    releases+=1
                    return true
                end
                assert(k=="VISE::_CREATE_RESULT" and sig=="u32->i32,h")
                polls+=1
                if polls==1 or mode=="timeout" or (mode=="late" and polls<42) then return 1,nil end
                if mode=="swapped" and polls>2 then return 2,ped end
                return 2,obj
            elseif h==obj then
                if k=="ENTITY::DOES_ENTITY_EXIST" then return deletes==0 end
                if k=="ENTITY::GET_ENTITY_MODEL" then return model end
                if k=="ENTITY::IS_ENTITY_AN_OBJECT" or k=="ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT" then return true end
                if k=="ENTITY::IS_ENTITY_ATTACHED" then return pins>unpins end
                if k=="ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY" then
                    assert((...)==ped)
                    return pins>unpins and mode~="foreign"
                end
                if k=="ENTITY::ATTACH_ENTITY_TO_ENTITY" then
                    assert(sig=="h,h,i32,v3,v3,b,b,b,b,i32->" and (...)==ped and select("#",...)==13 and releases==1)
                    pins+=1
                    return
                end
                assert(k=="ENTITY::DETACH_ENTITY" and sig=="h,b,b->" and pins>unpins)
                unpins+=1
                return
            elseif k=="OBJECT::DELETE_OBJECT" then
                assert(sig=="buf->" and buffer.readstring(h,0,16)==obj and pins==unpins)
                deletes+=1
                return
            elseif k=="PED::DELETE_PED" then
                assert(issued==0 or absent>=5)
            end
            return call(k,sig,h,...)
        end
        run(f,true)
        local function verify()
            f.unload("reload")
            local logs=table.concat(f.logs," ")
            equal("no-error",nil,logs:find("error ",1,true))
            if mode=="hash" or mode=="no-reader" or mode=="duplicate" or mode=="no-model"
                or mode=="player-change" or mode=="old-reader" then
                equal("no-model-or-request",0,issued+f.submitted+streams+f.streams)
                assert(logs:find(if mode=="player-change" then "unstable reader" else "preflight refused",1,true))
                return
            end
            assert(logs:find("stable player frames=60",1,true))
            equal("one-ped",1,f.submitted)
            equal("one-prop",1,issued)
            equal("ped-released",1,f.freed)
            equal("prop-released",if mode=="swapped" or mode=="timeout" then 0 else 1,releases)
            equal("attached",if mode=="foreign" or mode=="unknown" or mode=="success" then 1 else 0,pins)
            equal("detached",if mode=="unknown" or mode=="success" then 1 else 0,unpins)
            equal("cleanup",if mode=="success" or mode=="late" or mode=="unknown" then 1 else 0,deletes)
            if mode=="success" or mode=="late" then
                equal("confirmed",5,absent)
                equal("ped-cleanup",1,f.deleted)
                equal("model-releases",2,streams+f.streams)
                assert(logs:find(if mode=="success" then "prop verified" else "prop incomplete",1,true))
                assert(logs:find("drained issued=1 released=1 deletes=1 gameplay=0 slots=0 requests=0 tickets=0 guard=0 handles=0 tokens=0",1,true))
            else
                equal("hold-ped",0,f.deleted)
                assert(logs:find("unresolved prop, NPC held",1,true))
            end
        end
        return f,verify
    end
    -- The real callback runs once per frame. Split lengthy simulated waits
    -- across host ticks so the tester stays within the same instruction cap.
    local host,done
    local function batch(n)
        if not host then host,done=prepare() end
        for _=1,n do host.step(0.5) end
    end
    test("prop-warmup-"..mode,function()
        batch(60)
        equal("no-early-ped",0,host.submitted)
    end)
    local long=mode=="unknown" or mode=="timeout" or mode=="late"
    if long then
        for part=1,9 do
            test("prop-trial-"..mode.."-"..part,function() batch(10) end)
        end
    end
    test("prop-trial-"..mode,function()
        batch(if long then 10 else 100)
        done()
        host,done=nil,nil
    end)
end
end

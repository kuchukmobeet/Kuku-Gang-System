local run=require("@/fixture_bundle")
return function(test,equal,setup,player,ped)
for _,mode in ipairs({"success","model","blocked","changed","takeover","no-contact","bad-facing",
    "replacement","fallback-blocked","wrong-lid","dispatch-race","walking","no-guard","stuck","late-pose"}) do
    local f,starts,clears
    local function prepare()
        f=setup()
        run(f,false)
        equal("disarmed",nil,f.tick)
        starts,clears=0,0
        local listeners,obj,active,traceCount,departed={},string.rep("O",16),nil,0,false
        function f.events.on(name,fn)
            listeners[name]=listeners[name] or {}
            table.insert(listeners[name],fn)
        end
        function f.events.emit(name,key)
            local object=name=="kuku.object.generation.v1.read"
            local h=string.rep(string.char(tonumber(key:sub(9,10),16) or 0),16)
            local token=if object then (if mode=="changed" and starts>0 then "0007:004" else "0007:003")
                elseif f.targets[h] then "missing" elseif h==player then "0001:001" else "0002:001"
            local value=if key=="ping-v1" then (if object then "object-0.3.0" else "ped-0.3.0") else key..":"..token
            for _,fn in ipairs(listeners[name:gsub("read$","reply")]) do fn(value) end
        end
        function f.joaat() return 123 end
        local call=f.native.call
        local bin="0xD4CD0B6F41C4BED4"
        local use=0xE947F606
        local waiting=0
        function f.native.call(k,s,h,...)
            if k=="SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE" then return 7 end
            if k=="SHAPETEST::GET_SHAPE_TEST_RESULT" then
                traceCount+=1
                local hit,pos,_,thing=...
                buffer.writei32(hit,0,1)
                for i,v in ipairs({-5343.712,3505.884,66.868}) do buffer.writef32(pos,4*(i-1),v) end
                if mode=="wrong-lid" then buffer.writef32(pos,8,67.1) end
                buffer.writestring(thing,0,obj)
                return 2
            end
            if k=="ENTITY::GET_ENTITY_COORDS" then
                if h==player then return -5355,3484,66.6 end
                if h==obj then return -5343.712,3505.884,65.816 end
                if active==use or (mode=="stuck" and clears>0) then return -5343.376,3505.293,66.66 end
                return -5342.474,3503.712,66.67
            end
            if k=="ENTITY::GET_ENTITY_HEADING" then return if h==obj or mode=="bad-facing" then 3.659 else .517 end
            if k=="ENTITY::GET_ENTITY_MODEL" and h==obj then return if mode=="model" then "other" else bin end
            if k=="ENTITY::IS_ENTITY_AN_OBJECT" then return h==obj end
            if k=="MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD" then
                local _,z,out,normal=...
                buffer.writef32(out,0,z-1.6)
                buffer.writef32(normal,8,1)
                return true
            end
            if k=="PED::GET_CLOSEST_PED" then
                local _,_,_,_,_,out=...
                if mode=="blocked" or (mode=="takeover" and starts>0)
                    or (mode=="dispatch-race" and traceCount==4)
                    or (mode=="fallback-blocked" and clears>0 and h>-5343) then
                    buffer.writestring(out,0,player)
                    return true
                end
                if active==use and h< -5343 then buffer.writestring(out,0,ped) return true end
                return false
            end
            if k=="TASK::TASK_GO_TO_COORD_ANY_MEANS" then
                assert(h==ped and not active and clears==1)
                departed=true
                return
            end
            if k=="TASK::TASK_START_SCENARIO_AT_POSITION" or k=="TASK::TASK_START_SCENARIO_IN_PLACE_HASH" then
                assert(h==ped)
                starts+=1
                active=...
                if starts==2 then assert(departed) end
                assert(active==(if starts==1 then use else 0xAD5C9085))
                return
            end
            if k=="PED::IS_PED_USING_ANY_SCENARIO" then
                return active~=nil and mode~="walking" and not (mode=="no-guard" and starts==2)
            end
            if k=="PED::IS_PED_USING_SCENARIO_HASH" then return active==(...) and mode~="replacement" end
            if k=="ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME" then return 7 end
            if k=="ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE" then
                if mode=="late-pose" and waiting<58 then
                    waiting+=1
                    return -5343.3,3505.3,66.6
                end
                if mode=="no-contact" then return -5343.3,3505.3,66.6 end
                return -5343.69,3505.84,66.89
            end
            if k=="TASK::CLEAR_PED_TASKS" then
                assert(h==ped and active==use)
                clears+=1
                active=nil
                return
            end
            return call(k,s,h,...)
        end
        run(f,true)
    end
    test("fixture-start-"..mode,function()
        prepare()
        for _=1,60 do f.step(.2) end
        equal("no early submission",0,f.submitted)
    end)
    local parts=if mode=="no-guard" then 10 else 7
    for i=1,parts do
        test("fixture-"..mode..i,function()
            for _=1,10 do f.step(.25) end
            if i<parts then return end
            local logs=table.concat(f.logs," ")
            local early=mode=="model" or mode=="blocked" or mode=="wrong-lid"
            local success=mode=="success" or mode=="late-pose"
            assert(not logs:find("error ",1,true),logs)
            if not early then
                assert(logs:find("drained issued=1 released=1 deletes=1 gameplay=0 slots=0",1,true),mode.." "..logs:sub(-160))
            end
            equal("creations",if early then 0 else 1,f.submitted)
            equal("deletes",f.submitted,f.deleted)
            local guard=success or mode=="no-guard"
            equal("starts",if early or mode=="dispatch-race" then 0 elseif guard then 2 else 1,starts)
            equal("stops",if guard or mode=="fallback-blocked" or mode=="stuck" then 1 else 0,clears)
            equal("pass",success,logs:find("solo watch confirmed",1,true)~=nil)
            if success then assert(logs:find("after drain unchanged free",1,true),logs) end
        end)
    end
end
end

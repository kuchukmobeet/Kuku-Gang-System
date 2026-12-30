-- Test double shared by the in-process suite and the three-VM watcher test.
local Placement=require("@/placement")
local Tracked=require("@/tracked_peds")
return function(world,cfg,model,player,b)
    local n={count=0,releases=0,writes=0,results={},cfg=cfg,deletes=0,frame=0,reads=0}
    local ids={
        ["VISE::_CREATE_PED_TRACKED"]="0x5649534554525031",
        ["VISE::_CREATE_RESULT"]="0x5649534554525231",
        ["VISE::_CREATE_RELEASE"]="0x5649534554525831",
        ["PED::DELETE_PED"]="0x066C9A3A33F10EBF",
        ["MISC::GET_FRAME_COUNT"]="0x030EFF3E882056A7",
    }
    function n.available() return true end
    function n.resolve(key)
        if cfg.missing==key then return nil end
        return ids[key] or "0x0000000000000012"
    end
    function n.handle_valid(h) return type(h)=="string" and #h==16 and h~=string.rep("\0",16) end
    function n.call(key,sig,val,...)
        if cfg.error==key then error("unavailable") end
        if key=="VISE::_CREATE_PED_TRACKED" then
            assert(sig=="u64,v3,f32->u32" and val==model and select("#",...)==4)
            n.count+=1
            return cfg.id or n.count
        elseif key=="VISE::_CREATE_RESULT" then
            assert(sig=="u32->i32,h")
            n.reads+=1
            if cfg.changedResult and n.reads>1 then return 2,b end
            local r=n.results[val]
            if not r then return 1,nil end
            return r[1],r[2]
        elseif key=="VISE::_CREATE_RELEASE" then
            assert(sig=="u32->b" and n.results[val] and n.results[val][1]~=1)
            n.releases+=1
            return not cfg.releaseFailure
        elseif key=="STREAMING::HAS_MODEL_LOADED" then return not cfg.unloaded
        elseif key=="PLAYER::PLAYER_PED_ID" then return if cfg.noPlayer then nil else player
        elseif key=="ENTITY::DOES_ENTITY_EXIST" then return not cfg.gone and val~=n.absent
        elseif key=="MISC::GET_FRAME_COUNT" then return n.frame
        elseif key=="PED::IS_PED_IN_ANY_VEHICLE" then return cfg.vehicle==true
        elseif key=="PED::DELETE_PED" then
            n.deletes+=1
            n.deleted=buffer.readstring(val,0,16)
            if cfg.deleteError then error("ambiguous delete") end
            return
        elseif key=="ENTITY::IS_ENTITY_A_PED" then return not cfg.other
        elseif key=="PED::IS_PED_A_PLAYER" then return val==player or cfg.playerPed==true
        elseif key=="ENTITY::GET_ENTITY_MODEL" then return cfg.replacement or model
        elseif key=="ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT" then return not cfg.disowned end
        error("unexpected native")
    end
    local ledger=Placement.new(2)
    local tracker=Tracked.new(world,ledger,n,function(name)
        assert(name=="a_m_y_skater_01")
        return model
    end,function(h)
        if cfg.unknownLife then return nil end
        if h==n.absent then return nil,if cfg.noReader then "unavailable" else "missing" end
        return cfg.reuse or ("instance-"..h)
    end)
    return n,tracker
end

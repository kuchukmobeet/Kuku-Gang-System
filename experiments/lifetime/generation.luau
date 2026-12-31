-- Session-scoped reader for KukuGeneration. A result is evidence only for this call.
local Generation={}
local zero=string.rep("\0",16)
local function reader(events,object)
    local prefix=if object then "kuku.object.generation.v1." else "kuku.generation.v1."
    local serial,pending=0,nil
    events.on(prefix.."reply",function(reply)
        if not pending or type(reply)~="string" or reply:sub(1,41)~=pending.key..":" then return end
        pending.count+=1
        pending.value=reply:sub(42)
    end)
    return function(h)
        if type(h)~="string" or #h~=16 or h==zero or pending or serial>=0x7fffffff then
            return nil,"invalid"
        end
        serial+=1
        local key=string.format("%08X",serial)
        for i=1,16 do key..=string.format("%02X",string.byte(h,i)) end
        local query={key=key,count=0}
        pending=query
        local ok=pcall(events.emit,prefix.."read",key)
        pending=nil
        if not ok or query.count~=1 then return nil,if query.count==0 then "unavailable" else "ambiguous" end
        local token=query.value
        if token=="missing" then return nil,"missing" end
        if object then
            if token=="unknown" then return nil,"unknown" end
            if not token:match("^%x%x%x%x:[0-3]%x%x$") then return nil,"malformed" end
            return "object:"..token:upper()
        end
        if not token:match("^[0-3]%x%x%x:[0-3]%x%x$") then return nil,"malformed" end
        return token
    end
end
function Generation.new(events) return reader(events,false) end
function Generation.object(events) return reader(events,true) end
-- Check both channels before requesting a model. A reply proves only that
-- the correct version is listening. Handle evidence is still mandatory.
function Generation.preflight(events)
    local active, count, correct
    local function channel(name,expected)
        events.on(name.."reply",function(value)
            if not active then return end
            count+=1
            if active~=name or value~=expected then correct=false end
        end)
        return function()
            active,count,correct=name,0,true
            local ok=pcall(events.emit,name.."read","ping-v1")
            active=nil
            return ok and count==1 and correct
        end
    end
    local ped=channel("kuku.generation.v1.","ped-0.3.0")
    local object=channel("kuku.object.generation.v1.","object-0.3.0")
    return function() return ped() and object() end
end
return table.freeze(Generation)

-- Session-scoped reader for KukuGeneration. A result is evidence only for this call.
local Generation={}
local zero=string.rep("\0",16)
function Generation.new(events)
    local serial,pending=0,nil
    events.on("kuku.generation.v1.reply",function(reply)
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
        local ok=pcall(events.emit,"kuku.generation.v1.read",key)
        pending=nil
        if not ok or query.count~=1 then return nil,if query.count==0 then "unavailable" else "ambiguous" end
        local token=query.value
        if token=="missing" then return nil,"missing" end
        if not token:match("^[0-3]%x%x%x:[0-3]%x%x$") then return nil,"malformed" end
        return token
    end
end
return table.freeze(Generation)

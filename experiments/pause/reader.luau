-- Request one fresh observation synchronously. No cached permission.
local Pause={}
function Pause.new(events)
    local serial,pending=0,nil
    events.on("kuku.pause.v1.reply",function(body)
        if not pending or type(body)~="string" or body:sub(1,9)~=pending.prefix then return end
        pending.count+=1
        pending.state,pending.epoch=body:match("^%d+:(%a+):(%d+)$")
    end)
    return function()
        if pending or serial>=99999999 then return "unknown" end
        serial+=1
        local key=string.format("%08d",serial)
        local q={prefix=key..":",count=0}
        pending=q
        local ok=pcall(events.emit,"kuku.pause.v1.read",key)
        pending=nil
        if not ok or q.count~=1 or (q.state~="hidden" and q.state~="visible") then return "unknown" end
        local epoch=tonumber(q.epoch)
        if not epoch or epoch<1 or epoch>9007199254740991 then return "unknown" end
        return q.state,epoch
    end
end
return table.freeze(Pause)

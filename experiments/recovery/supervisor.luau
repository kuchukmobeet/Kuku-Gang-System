-- A single reservation for this run. Never accept a caller-supplied ID, handle,
-- proof or delete target. The issuer supplies the native result synchronously.
local supervisor={}
local rpc=vise.exports
local ticket,id,tracker,last,stale,age=nil,nil,nil,nil,0,0
local function pulse()
    local ok,current,beat=pcall(rpc.call,channel.."pulse")
    if not ok then return nil,"missing" end
    if current~=id then return nil,"replaced" end
    if type(beat)~="number" or not (beat>=0 and beat%1==0) or (last and beat<last) then
        return nil,"invalid"
    end
    return beat
end
function supervisor.listen(start)
    rpc.provide(channel.."start",function(requestMode)
        if requestMode~=mode or ticket or not rpc.has(channel.."issue") then return false end
        return start()
    end)
end
function supervisor.issue(...)
    return rpc.call(channel.."issue",...)
end
function supervisor.record(reservation,request,transport)
    ticket,id,tracker=reservation,request,transport
    last=pulse()
    local ok,code=pcall(call,result,"u32->i32,h",id)
    local p=ticket.position
    log(string.format("mode=%s id=%d target=%.2f,%.2f,%.2f registered=%s beat=%s",mode,id,p[1],p[2],p[3],
        tostring(if ok then code else "unknown"),tostring(last)))
end
local function lost(reason)
    local e=tracker.byTicket[ticket]
    local code="released"
    if tracker.byId[id] then
        local ok,value=pcall(call,result,"u32->i32,h",id)
        code=tostring(if ok then value else "unknown")
    end
    log(string.format("loss=%s id=%d state=%s binding=%s held=%d ticks=%d",reason,id,code,
        e and e.status or "none",tracker.ledger.count,age))
    return true
end
function supervisor.lost()
    age+=1
    local beat,why=pulse()
    if not beat then return lost(why) end
    stale=if beat==last then stale+1 else 0
    last=beat
    if stale>=12 then return lost("heartbeat") end
    if age>=1200 then return lost("test-limit") end
    local e=tracker.byTicket[ticket]
    if not e then return lost("terminal") end
    if e.status=="pending" and not e.observed then
        local active,status=tracker:poll(ticket,mode~="active")
        if active or status=="ready-held" then
            local b=tracker.ledger.bindings[ticket.memberId]
            log(string.format("id=%d %s token=%s beat=%d",id,active and "active" or status,
                tostring(b.identity or e.observed.identity),beat))
        elseif status~="pending" then return lost(status) end
    end
    return false
end

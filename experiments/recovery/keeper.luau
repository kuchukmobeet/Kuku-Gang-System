-- One reservation per independent keeper. Both client VMs expose only
-- liveness. Neither receives native IDs, handles, or a way to adopt a job.
local Keeper={}
Keeper.__index=Keeper

function Keeper.client(vise,name)
    local accepted,beat=false,0
    vise.exports.provide(name,function(claim)
        if claim then
            if accepted or beat==0 then return false,beat end
            accepted=true
        end
        return accepted,beat
    end)
    vise.on_tick(function() beat+=1 end)
end

function Keeper.new(tracker,rpc,channel)
    return setmetatable({tracker=tracker,rpc=rpc,phase="idle",clients={
        {name=channel.."issuer",stale=0},{name=channel.."supervisor",stale=0},
    }},Keeper)
end

local function observe(self,client,claim)
    if not self.rpc.has(client.name) then return "missing" end
    local ok,accepted,beat=pcall(self.rpc.call,client.name,claim)
    if not ok or accepted~=true then return "unclaimed" end
    if type(beat)~="number" or not (beat>0 and beat%1==0) or (client.last and beat<client.last) then
        return "invalid"
    end
    client.stale=if beat==client.last then client.stale+1 else 0
    client.last=beat
    if client.stale>=12 then return "stalled" end
    return "ok"
end

-- Called only by the keeper's local placement dispatch. A replacement
-- client starts unclaimed and cannot attach to an in-flight reservation.
function Keeper:submit(ticket)
    if self.phase~="idle" then return false,"spent" end
    self.phase="closed"
    for _,client in ipairs(self.clients) do
        local status=observe(self,client,true)
        if status~="ok" then return false,status end
    end
    local submitted,why=self.tracker:submit(ticket)
    if not submitted then
        if submitted==nil then self.phase="quarantined" end
        return submitted,why
    end
    self.ticket,self.phase=ticket,"watching"
    return true
end

function Keeper:tick(expired)
    local tracker,ticket=self.tracker,self.ticket
    if self.phase~="watching" and self.phase~="draining" then return self.phase end
    if not tracker:current() then
        self.phase="quarantined"
        return self.phase,"world-changed"
    end
    if self.phase=="watching" then
        local a=observe(self,self.clients[1],false)
        local b=observe(self,self.clients[2],false)
        if expired or a~="ok" or b~="ok" then
            self.loss=if expired then "test-limit" else a.."/"..b
            self.phase=if tracker:cancel(ticket) then "draining" else "quarantined"
            return self.phase,self.loss
        end
        local entry=tracker.byTicket[ticket]
        if entry.status=="active" then return self.phase,"active" end
        tracker:poll(ticket)
    else
        tracker:drain(ticket)
    end
    local entry=tracker.byTicket[ticket]
    if not entry then self.phase="finished"
    elseif entry.status=="quarantined" then self.phase="quarantined" end
    return self.phase,entry and entry.status
end

return table.freeze(Keeper)

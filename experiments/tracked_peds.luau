-- Phase 9 experiment. Used by the offline harness and isolated live test bundle.
-- No native dispatch on import. Do not install as a loose game script.
local Ownership = require("@/ownership")
local Transition = require("@/transition")
local Tracked = {}
Tracked.__index = Tracked

local create = "VISE::_CREATE_PED_TRACKED"
local result = "VISE::_CREATE_RESULT"
local release = "VISE::_CREATE_RELEASE"
local required = {
    [create] = "0x5649534554525031",
    [result] = "0x5649534554525231",
    [release] = "0x5649534554525831",
    ["PED::DELETE_PED"] = "0x066C9A3A33F10EBF",
    ["MISC::GET_FRAME_COUNT"] = "0x030EFF3E882056A7",
    ["PED::IS_PED_IN_ANY_VEHICLE"] = true,
    ["PLAYER::PLAYER_PED_ID"] = true,
    ["ENTITY::DOES_ENTITY_EXIST"] = true,
    ["ENTITY::IS_ENTITY_A_PED"] = true,
    ["PED::IS_PED_A_PLAYER"] = true,
    ["ENTITY::GET_ENTITY_MODEL"] = true,
    ["ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT"] = true,
    ["STREAMING::HAS_MODEL_LOADED"] = true,
}
local function hash(value)
    return type(value)=="string" and #value==18 and value:match("^0x%x+$") and value~="0x0000000000000000"
end

function Tracked.available(native)
    if not native or type(native.call)~="function" or type(native.handle_valid)~="function" then return false end
    local ok,ready=pcall(native.available)
    if not ok or ready~=true then return false end
    for name,expected in pairs(required) do
        local found,id=pcall(native.resolve,name)
        if not found or not hash(id) or (expected~=true and id~=expected) then return false,name end
    end
    return true
end

-- modelHash and lifetime must come from independently verified providers.
-- In particular, a cached result, a ticket ID or a model match is no lifetime check.
function Tracked.new(world,ledger,native,modelHash,lifetime)
    return setmetatable({world=world,ledger=ledger,native=native,modelHash=modelHash,lifetime=lifetime,
        session=world.state.sessionId,epoch=world.physicalEpoch,guard=Ownership.new(ledger,world.state.sessionId),
        byId={},byTicket={},blocked=false},Tracked)
end

local function resident(self,t)
    local state=self.world.state
    local row=state.records[t.memberId]
    local b=self.ledger.bindings[t.memberId]
    if self.world.suspended or self.world.physicalBlocked or state.sessionId~=self.session
        or t.sessionId~=self.session or t.preview or not b or b.ticket~=t
        or not row or row.kind~="resident" or row.data.status~="eligible"
        or row.data.homeTerritoryId~=t.territoryId or state.owners[t.territoryId]~=row.data.factionId then return nil end
    return row
end

local function hold(self,entry,reason)
    self.guard:stop(entry.request,"uncertain")
    entry.status,entry.reason="quarantined",reason
    return nil,reason
end

-- Once continuity is broken, old IDs may already refer to a new world.
-- Seal the entire transport, including held results and pending deletions.
function Tracked:current()
    if self.sealed then return false end
    local world=self.world
    if (not self.boundary or self.boundary:continuous())
        and not world.suspended and not world.physicalBlocked and world.state.sessionId==self.session
        and world.physicalEpoch==self.epoch then return true end
    self.sealed,self.blocked=true,true
    for _,e in pairs(self.byTicket) do hold(self,e,"world-changed") end
    return false
end

-- A trusted teardown observation for the original session is required.
-- This discards bookkeeping only. Never poll, release or delete across saves.
function Tracked:confirmTeardown(session,proof)
    if not self.sealed or self.discarded or session~=self.session or not Transition.consume(self,proof) then return false end
    -- Refuse a shared or incomplete ledger before dropping even one ticket.
    local count=0
    for ticket,e in pairs(self.byTicket) do
        local b=self.ledger.bindings[ticket.memberId]
        if not b or b.ticket~=ticket or e.request.ticket~=ticket
            or self.guard.requests[ticket.memberId]~=e.request then return false end
        count+=1
    end
    if count~=self.ledger.count then return false end
    for id,b in pairs(self.ledger.bindings) do
        if b.ticket.memberId~=id or not self.byTicket[b.ticket] then return false end
    end
    for id,r in pairs(self.guard.requests) do
        if r.ticket.memberId~=id or not self.byTicket[r.ticket] then return false end
    end
    for ticket,e in pairs(self.byTicket) do
        if not self.guard:stop(e.request,"teardown") then return false end
        self.byTicket[ticket]=nil
    end
    table.clear(self.byId)
    self.discarded=true
    return true
end

local function present(native,h)
    if type(h)~="string" or #h~=16 or h==string.rep("\0",16) then return false end
    local ok,valid=pcall(native.handle_valid,h)
    return ok and valid==true
end

local function preflight(self,row)
    local n=self.native
    if self.blocked or type(self.lifetime)~="function" or not Tracked.available(n) then return nil end
    local model=self.modelHash(row.data.model)
    if not hash(model) or n.call("STREAMING::HAS_MODEL_LOADED","u64->b",model)~=true then return nil end
    local player=n.call("PLAYER::PLAYER_PED_ID","->h")
    if not present(n,player) or n.call("ENTITY::DOES_ENTITY_EXIST","h->b",player)~=true then return nil end
    local stamp=self.lifetime(player)
    if type(stamp)~="string" or stamp=="" then return nil end
    return model,player,stamp
end

-- Use as a Placement dispatch result. False guarantees no submission was attempted.
-- Nil leaves the physical reservation held even if native dispatch threw or returned zero.
function Tracked:submit(ticket)
    if not self:current() then return false,"world-changed" end
    if self.byTicket[ticket] then return nil,"duplicate-ticket" end
    local row=resident(self,ticket)
    if not row then return false,"ineligible" end
    local ok,model,player,stamp=pcall(preflight,self,row)
    if not ok or not model or not self:current() then return false,"unavailable" end
    local r=self.guard:begin(ticket,model,row.bindingGeneration)
    if not r then return nil,"reservation-conflict" end
    local entry={request=r,status="pending",modelName=row.data.model,player=player,playerStamp=stamp}
    self.byTicket[ticket]=entry
    local p=ticket.position
    local sent,id=pcall(self.native.call,create,"u64,v3,f32->u32",model,p[1],p[2],p[3],ticket.headingRadians)
    if not sent or type(id)~="number" or not (id>=1 and id<=4294967295 and id%1==0) then
        self.blocked=true
        return hold(self,entry,"uncertain-dispatch")
    end
    if self.byId[id] then
        self.blocked=true
        hold(self,self.byId[id],"duplicate-id")
        self.byId[id]=nil
        return hold(self,entry,"duplicate-id")
    end
    entry.id=id
    self.byId[id]=entry
    if not self:current() then return nil,"world-changed" end
    return true,id
end

local function proof(self,e)
    local n,r,h=self.native,e.request,e.handle
    local row=resident(self,r.ticket)
    if not row or row.bindingGeneration~=r.generation or row.data.model~=e.modelName or not present(n,h) then return nil end
    local player=n.call("PLAYER::PLAYER_PED_ID","->h")
    if not present(n,player) or player==h or n.call("ENTITY::DOES_ENTITY_EXIST","h->b",player)~=true
        or n.call("ENTITY::DOES_ENTITY_EXIST","h->b",h)~=true
        or n.call("ENTITY::IS_ENTITY_A_PED","h->b",h)~=true
        or n.call("PED::IS_PED_A_PLAYER","h->b",h)~=false
        or n.call("ENTITY::GET_ENTITY_MODEL","h->u64",h)~=r.model
        or n.call("ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT","h->b",h)~=true then return nil end
    local identity=self.lifetime(h)
    if player~=e.player or self.lifetime(player)~=e.playerStamp or identity==e.playerStamp
        or type(identity)~="string" or identity=="" then return nil end
    return {token=r,session=r.session,generation=r.generation,member=r.ticket.memberId,model=r.model,
        handle=h,identity=identity,player=player,correlated=true,exists=true,isPlayer=false}
end

function Tracked:cancel(ticket)
    if not self:current() then return false end
    local entry=self.byTicket[ticket]
    if not entry then return false end
    if entry.cancelled then return true end
    if entry.status=="active" then
        -- The guard still holds the exact handle and generation after host release.
        if not self.ledger:update(ticket,"retiring") then
            hold(self,entry,"reservation-lost")
            return false
        end
        entry.cancelled,entry.status=true,"cleanup-ready"
        return true
    end
    if entry.status~="pending" or not entry.id or self.byId[entry.id]~=entry then return false end
    if not self.ledger:update(ticket,"retiring") then return false end
    entry.cancelled=true
    entry.status="cancelling"
    return true
end

-- Poll on subsequent ticks, including after cancellation or timeout. Keep the
-- exact result on the ticket before dropping the host's request slot.
function Tracked:poll(ticket,deferRelease)
    local e=self.byTicket[ticket]
    if not e or not e.id or self.byId[e.id]~=e then return nil,"not-pending" end
    if not self:current() then return nil,"world-changed" end
    local ok,state,h=pcall(self.native.call,result,"u32->i32,h",e.id)
    if not self:current() then return nil,"world-changed" end
    if not ok then return hold(self,e,"poll-error") end
    if state==0 then
        self.byId[e.id]=nil
        self.blocked=true
        return hold(self,e,"unknown-request")
    end
    if e.observed and state~=2 then return hold(self,e,"result-regressed") end
    if state==1 then return nil,e.reason or "pending" end
    if state~=2 and state~=3 then return hold(self,e,"invalid-result") end
    local cleanupProof
    if state==2 then
        e.handle=h
        if deferRelease and e.status=="pending" then
            -- Remember the first proven incarnation while the owner still holds the result.
            local checked,p=pcall(proof,self,e)
            if not self:current() then return nil,"world-changed" end
            if checked and p and (not e.observed or (e.observed.handle==h and e.observed.identity==p.identity)) then
                e.observed=p
                return nil,"ready-held"
            end
            hold(self,e,"observation-lost")
        end
        if e.status=="cancelling" and present(self.native,h) then
            -- Capture proof before relinquishing the only request-specific link.
            local checked,p=pcall(proof,self,e)
            if not self:current() then return nil,"world-changed" end
            local read,code,again=pcall(self.native.call,result,"u32->i32,h",e.id)
            if checked and p and read and code==2 and again==h
                and (not e.observed or (e.observed.handle==h and e.observed.identity==p.identity)) then
                cleanupProof=p
            end
        end
    end
    if not self:current() then return nil,"world-changed" end
    local called,released=pcall(self.native.call,release,"u32->b",e.id)
    self.byId[e.id]=nil
    if not self:current() then return nil,"world-changed" end
    if not called or released~=true then
        self.blocked=true
        return hold(self,e,"release-uncertain")
    end
    if state==3 then
        if not self.guard:stop(e.request,"retired") then return hold(self,e,"ledger-conflict") end
        self.byTicket[ticket]=nil
        return nil,"creation-failed"
    end
    if not present(self.native,h) then return hold(self,e,"invalid-handle") end
    if e.status=="cancelling" then
        if self.blocked or not cleanupProof or not self.guard:retainForCleanup(e.request,cleanupProof) then
            return hold(self,e,"cleanup-unproven")
        end
        e.status="cleanup-ready"
        return nil,"cleanup-ready"
    end
    if e.status~="pending" then return hold(self,e,"late-result") end
    local read,p=pcall(proof,self,e)
    if not self:current() then return nil,"world-changed" end
    if not read or not p or (e.observed and (e.observed.handle~=h or e.observed.identity~=p.identity))
        or not self.guard:arrive(e.request,p) then return hold(self,e,"identity-unproven") end
    e.status="active"
    return true
end

-- Never call a gameplay callback on a cancelled result. Only this exact
-- DELETE_PED may run, once, after revalidation following terminal release.
local function retire(self,e)
    local n,h=self.native,e.handle
    local p=proof(self,e)
    if not p or not self.guard:canRetire(e.request,p)
        or n.call("PED::IS_PED_A_PLAYER","h->b",e.player)~=true
        or n.call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",h,false,false,false)~=false
        or n.resolve("PED::DELETE_PED")~="0x066C9A3A33F10EBF"
        or n.resolve("MISC::GET_FRAME_COUNT")~="0x030EFF3E882056A7" then return false end
    if not self:current() then return false end
    local handle=buffer.create(16)
    buffer.writestring(handle,0,h,16)
    e.status,e.absent,e.deleteIssued="confirming",0,true
    n.call("PED::DELETE_PED","buf->",handle)
    return true
end

local function absent(self,e)
    local n=self.native
    if n.call("PLAYER::PLAYER_PED_ID","->h")~=e.player
        or n.call("ENTITY::DOES_ENTITY_EXIST","h->b",e.player)~=true
        or self.lifetime(e.player)~=e.playerStamp then return nil end
    local frame=n.call("MISC::GET_FRAME_COUNT","->i32")
    if type(frame)~="number" or frame%1~=0 or frame<0 or (e.frame and frame<e.frame) then return nil end
    if frame==e.frame then return false end
    -- Bound observation after deletion. Never retry an ambiguous native write.
    e.samples=(e.samples or 0)+1
    if e.samples>150 then return nil end
    e.frame=frame
    local live=n.call("ENTITY::DOES_ENTITY_EXIST","h->b",e.handle)
    local id,why=self.lifetime(e.handle)
    if live==false and id==nil and why=="missing" then
        e.absent+=1
    elseif live==true and id and self.guard.identities[id]==e.request then
        e.absent=0
    else
        return nil
    end
    return e.absent>=5
end

function Tracked:drain(ticket)
    if not self:current() then return nil,"world-changed" end
    local e=self.byTicket[ticket]
    if not e or not e.cancelled then return nil,"not-cancelled" end
    if e.id and self.byId[e.id]==e then return self:poll(ticket) end
    if e.status~="cleanup-ready" and e.status~="confirming" then return nil,e.reason or "blocked" end
    if self.blocked then return hold(self,e,"context-lost") end
    if e.status=="cleanup-ready" then
        local ok,issued=pcall(retire,self,e)
        if not ok or not issued then return hold(self,e,"retirement-unproven") end
        return nil,"delete-issued"
    end
    local ok,done=pcall(absent,self,e)
    if not self:current() then return nil,"world-changed" end
    if not ok or done==nil then return hold(self,e,"absence-unknown") end
    if not done then return nil,"confirming" end
    if not self.guard:stop(e.request,"retired") then return hold(self,e,"ledger-conflict") end
    self.byTicket[ticket]=nil
    return true,"retired"
end

local function authorized(self,ticket)
    if not self:current() then return nil end
    local e=self.byTicket[ticket]
    if not e or e.status~="active" then return nil end
    local ok,p=pcall(proof,self,e)
    if not self:current() then return nil end
    if not ok or not self.guard:canWrite(e.request,p) then return hold(self,e,"identity-lost") end
    return e,p
end

function Tracked:owns(ticket)
    return authorized(self,ticket)~=nil
end

function Tracked:write(ticket,apply)
    local e,p=authorized(self,ticket)
    if not e then return false end
    local applied,value=self.guard:write(e.request,p,apply)
    if not self:current() then return false end
    if not applied or value~=true then hold(self,e,"write-unconfirmed") return false end
    return true
end

return table.freeze(Tracked)

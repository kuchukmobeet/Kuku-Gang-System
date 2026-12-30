-- A boundary for an adapter with definitive, repeatable identity evidence.
-- The installed director cannot supply this contract. No native writes here.
local Ownership={}
Ownership.__index=Ownership

function Ownership.new(ledger,session)
    return setmetatable({ledger=ledger,session=session,requests={},handles={},identities={},writes=0},Ownership)
end

function Ownership:begin(ticket,model,generation)
    local pending=self.ledger.bindings[ticket.memberId]
    if not pending or pending.status~="pending" or pending.ticket~=ticket or ticket.sessionId~=self.session
        or self.requests[ticket.memberId] or not model or generation==nil then return nil end
    local request=table.freeze({ticket=ticket,model=model,generation=generation,session=self.session})
    self.requests[ticket.memberId]=request
    return request
end

local function verify(self,r,proof)
    local t=r.ticket
    local binding=self.ledger.bindings[t.memberId]
    return self.requests[t.memberId]==r and self.session==r.session and binding and binding.ticket==t
        and proof and proof.token==r and proof.member==t.memberId and proof.model==r.model
        and proof.generation==r.generation and proof.session==self.session and proof.exists==true
        and proof.handle and proof.player and proof.handle~=proof.player and proof.isPlayer==false
        and type(proof.identity)=="string" and proof.identity~="" and proof.correlated==true
end

local function bind(self,r,proof,expected,status)
    if not verify(self,r,proof) or self.handles[proof.handle] or self.identities[proof.identity] then return false end
    local b=self.ledger.bindings[r.ticket.memberId]
    if b.status~=expected or b.handle then return false end
    self.handles[proof.handle]=r
    self.identities[proof.identity]=r
    b.handle,b.identity=proof.handle,proof.identity
    return self.ledger:update(r.ticket,status)
end

function Ownership:arrive(r,proof)
    return bind(self,r,proof,"pending","active")
end

-- A cancelled arrival can reserve its exact identity for disposal only.
-- Keeping this separate from arrive means gameplay can never acquire it.
function Ownership:retainForCleanup(r,proof)
    return bind(self,r,proof,"retiring","retiring")
end

function Ownership:canRetire(r,proof)
    if not verify(self,r,proof) or self.handles[proof.handle]~=r or self.identities[proof.identity]~=r then return false end
    local b=self.ledger.bindings[r.ticket.memberId]
    return b.status=="retiring" and b.handle==proof.handle and b.identity==proof.identity
end

function Ownership:canWrite(r,proof)
    if not verify(self,r,proof) or self.handles[proof.handle]~=r or self.identities[proof.identity]~=r then return false end
    local b=self.ledger.bindings[r.ticket.memberId]
    return b.status=="active" and b.handle==proof.handle and b.identity==proof.identity
end

function Ownership:write(r,proof,apply)
    if not self:canWrite(r,proof) then return false end
    self.writes+=1
    return pcall(apply,proof.handle)
end

function Ownership:stop(r,result)
    if self.requests[r.ticket.memberId]~=r then return false end
    local b=self.ledger.bindings[r.ticket.memberId]
    if not b or b.ticket~=r.ticket then return false end
    if result~="retired" and result~="teardown" and not (result=="unqueued" and b.status=="pending") then
        self.ledger:update(r.ticket,"uncertain")
        return false
    end
    if b.handle then self.handles[b.handle]=nil end
    if b.identity then self.identities[b.identity]=nil end
    self.requests[r.ticket.memberId]=nil
    return self.ledger:update(r.ticket,"departed")
end

return table.freeze(Ownership)

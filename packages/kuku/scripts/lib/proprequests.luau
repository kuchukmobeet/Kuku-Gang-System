-- Optional asynchronous adapter for a single cosmetic object per member.
-- Never release a pending creation. A late arrival still needs disposal.
local Records = require("@/records")
local Catalog = require("@/catalog")
local Requests = {}

local function hold(p)
    p.stage = "held"
    return p.stage
end

local function finish(q, ticket, p)
    if not q.queue:releaseProp(ticket.memberId, p.token) then return hold(p) end
    q.props[ticket] = nil
    return "empty"
end

function Requests.start(q, ticket, model)
    local field = q.field
    if q.closed or not Catalog.id(model) or q.props[ticket] or not field.tracker:owns(ticket) then return nil end
    for _, name in ipairs({"submitProp", "propResult", "releasePropRequest", "propEvidence",
        "attach", "detach", "retireProp", "propState", "propAbsence"}) do
        if type(field.adapter[name]) ~= "function" then return nil end
    end
    local token = q.queue:reserveProp(ticket.memberId)
    if not token then return nil end
    local p = {async = true, token = token, model = model, stage = "submitting"}
    q.props[ticket] = p
    local ok, id = pcall(field.adapter.submitProp, ticket, token, model)
    if ok and id == false then finish(q, ticket, p) return nil end
    if not ok or not Records.integer(id) or id == 0 or id > 4294967295 or not field.tracker:owns(ticket) then
        hold(p)
        return nil
    end
    p.request = id
    for _, other in pairs(q.props) do
        if other ~= p and other.request == id and not other.released then
            hold(other)
            hold(p)
            return nil
        end
    end
    p.stage = "pending"
    return token
end

local function evidence(field, ticket, p)
    local s = field:read(ticket, "propEvidence", p.identity, p.handle)
    if type(s) ~= "table" or s.identity ~= p.identity or s.handle ~= p.handle
        or s.model ~= p.model or s.kind ~= "object" or s.exists ~= true or s.owned ~= true
        or s.epoch ~= field.tracker.epoch or not Records.integer(s.frame)
        or (p.frame and s.frame < p.frame) then return nil end
    if s.parent == false then return "free", s.frame end
    local owner = field.tracker.ledger.bindings[ticket.memberId]
    if owner and owner.ticket == ticket and s.parent == owner.handle
        and s.parentIdentity == owner.identity then return "attached", s.frame end
    return nil
end

local function receive(q, ticket, p)
    local field = q.field
    local reply = field:read(ticket, "propResult", p.request, p.token)
    if type(reply) ~= "table" or reply.token ~= p.token or reply.request ~= p.request then return hold(p) end
    local status = reply.status
    if status == "pending" then
        if reply.identity or reply.handle or reply.noEntity then return hold(p) end
        return p.stage
    end
    if status == "ready" then
        if reply.noEntity or type(reply.identity) ~= "string" or reply.identity == "" or type(reply.handle) ~= "string"
            or #reply.handle ~= 16 or reply.handle == string.rep("\0", 16) then return hold(p) end
        p.identity, p.handle = reply.identity, reply.handle
        if field.tracker.guard.handles[p.handle] then return hold(p) end
        for _, other in pairs(q.props) do
            if other ~= p and (other.identity == p.identity or other.handle == p.handle) then
                hold(other)
                return hold(p)
            end
        end
        local state, frame = evidence(field, ticket, p)
        if state ~= "free" then return hold(p) end
        p.frame = frame
    elseif status ~= "failed" or reply.noEntity ~= true or reply.handle or reply.identity then
        return hold(p)
    end
    p.stage = "releasing"
    if not field:perform(ticket, "releasePropRequest", p.request, p.token) then return hold(p) end
    p.released = true
    if status == "failed" then return finish(q, ticket, p) end
    p.stage = "owned"
    return p.stage
end

local function step(q, ticket, p)
    local field = q.field
    if not field.tracker:owns(ticket) then return hold(p) end
    if p.stage == "pending" then return receive(q, ticket, p) end
    local state, frame = evidence(field, ticket, p)
    if not state then return hold(p) end
    if frame == p.frame then return p.stage end
    p.frame = frame
    if p.stage == "attaching" then
        if state == "attached" then p.stage = "attached" end
        return p.stage
    elseif p.stage == "detaching" then
        if state == "free" then p.stage = "owned" end
        return p.stage
    end
    local operation, after
    if p.stage == "attached" and state == "attached" then
        if not p.cancelled then return p.stage end
        operation, after = "detach", "detaching"
    elseif p.stage == "owned" and state == "free" then
        if p.cancelled then operation, after = "retireProp", "retiring"
        else operation, after = "attach", "attaching" end
    else
        return hold(p)
    end
    if not field:perform(ticket, operation, p.identity, p.handle, p.model) then return hold(p) end
    p.stage, p.absent = after, 0
    return after
end

function Requests.poll(q, ticket, token, cancel)
    local p = q.props[ticket]
    if not p or not p.async or token ~= p.token then return "stale" end
    if cancel or q.closed then p.cancelled = true end
    if p.busy or p.stage == "held" or p.stage == "submitting" or p.stage == "retiring" then return p.stage end
    p.busy = true
    local ok, result = pcall(step, q, ticket, p)
    p.busy = nil
    if not ok then return hold(p) end
    return result
end

return table.freeze(Requests)

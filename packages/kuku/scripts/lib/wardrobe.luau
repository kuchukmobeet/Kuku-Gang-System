local Appearance = require("@/appearance")
local Catalog = require("@/catalog")
local Factions = require("@/factions")
local Records = require("@/records")
local Wardrobe = {}
Wardrobe.__index = Wardrobe

function Wardrobe.new(field, capacity)
    return setmetatable({field = field, queue = Appearance.new(field.tracker.world, capacity),
        pending = {}, held = {}, props = {}}, Wardrobe)
end

-- The adapter creates a dedicated request or collection for this job.
-- Never release a borrowed object, a zero ID or an ambiguous allocation.
local function acquire(self, job, kind, ...)
    local ok, lease = pcall(self.field.adapter[kind], ...)
    if ok and (lease == false or (type(lease) == "table" and (lease.id == 0 or lease.owned == false))) then
        return false
    end
    if not ok or type(lease) ~= "table" or not Records.integer(lease.id) or lease.owned ~= true then
        self.held[job.ticket] = job
        return false
    end
    job[kind] = lease.id
    return true
end

local function release(self, job, kind)
    local id = job[kind]
    if not id then return true end
    if not self.field.tracker:current() then self.held[job.ticket] = job return false end
    local ok, confirmed = pcall(self.field.adapter.release, kind, id)
    if not ok or confirmed ~= true then self.held[job.ticket] = job return false end
    job[kind] = nil
    return true
end

local function finish(self, job, status)
    self.pending[job.ticket] = nil
    release(self, job, "collection")
    release(self, job, "outfit")
    if self.held[job.ticket] then status = "cleanup-unconfirmed" end
    self.queue:complete(job.selection, if status == "applied" then "applied"
        elseif status == "model-default" then "model-default" else "unknown")
    return status
end

function Wardrobe:start(ticket, now, timeout)
    if self.closed then return nil, "closed" end
    if self.pending[ticket] or self.held[ticket] then return nil, "busy" end
    if not Records.integer(now) or not Records.integer(timeout) or timeout == 0 then return nil, "invalid-time" end
    local body = self.field:read(ticket, "body")
    if type(body) ~= "table" then return nil, "unknown-body" end
    local selection, issue = self.queue:queue(ticket.memberId, body)
    if not selection then return nil, issue end
    local job = {ticket = ticket, selection = selection, deadline = now + timeout, last = now, stage = "verify"}
    self.pending[ticket] = job
    local row = self.field.tracker.world.state.records[ticket.memberId].data
    local desired = selection.desired
    if row.model ~= desired.model or row.lookId ~= desired.lookId then
        return nil, finish(self, job, "mismatch")
    end
    for slot in pairs(Catalog.body) do
        if selection.body[slot] == nil then return nil, finish(self, job, "unknown-body") end
    end
    if desired.look.kind == "model_default" then return job end
    if desired.look.kind ~= "outfit" or self.field:read(ticket, "supportsOutfit", desired.model, desired.look.outfit) ~= true then
        return nil, finish(self, job, "unsupported")
    end
    if not acquire(self, job, "outfit", desired.model, desired.look.outfit) then
        return nil, finish(self, job, "refused")
    end
    job.stage = "stream"
    return job
end

function Wardrobe:cancel(job)
    if self.pending[job.ticket] ~= job then return "stale" end
    return finish(self, job, "cancelled")
end

local function preserved(body, observed)
    if type(observed) ~= "table" then return false end
    for slot in pairs(Catalog.body) do
        if body[slot] ~= observed[slot] then return false end
    end
    return true
end

function Wardrobe:tick(job, now)
    local ticket, selection, field = job.ticket, job.selection, self.field
    if self.pending[ticket] ~= job then return "stale" end
    if not Records.integer(now) or now < job.last or now >= job.deadline then return finish(self, job, "timeout") end
    job.last = now
    if Factions.member(field.tracker.world.state, ticket.memberId) ~= selection.row or not field.tracker:owns(ticket) then
        return finish(self, job, "binding-lost")
    end
    if job.stage == "verify" then
        if not preserved(selection.body, field:read(ticket, "body")) then return finish(self, job, "body-changed") end
        if field:read(ticket, "look") ~= selection.desired.lookId then return "awaiting-readback" end
        return finish(self, job, if selection.desired.look.kind == "model_default" then "model-default" else "applied")
    end
    local id = job.collection or job.outfit
    local status = field:read(ticket, "poll", job.stage, id)
    if status == "pending" then return status end
    if status ~= "ready" then return finish(self, job, "load-failed") end
    if job.stage == "stream" then
        if not acquire(self, job, "collection") then return finish(self, job, "refused") end
        -- Copy current clothing and insert only the verified non-body items.
        if field:read(ticket, "prepare", job.collection, job.outfit, selection.body) ~= true then
            return finish(self, job, "prepare-failed")
        end
        if field:read(ticket, "load", job.collection) ~= true then return finish(self, job, "load-failed") end
        job.stage = "appearance"
        return job.stage
    end
    if not preserved(selection.body, field:read(ticket, "body"))
        or not preserved(selection.body, field:read(ticket, "collectionBody", job.collection)) then
        return finish(self, job, "body-changed")
    end
    if not field:perform(ticket, "apply", job.collection) then return finish(self, job, "apply-failed") end
    job.stage = "verify"
    return job.stage
end

-- The object adapter must independently verify the prop generation and
-- ownership. Keep its capacity charged until a separate absence observation.
function Wardrobe:attach(ticket, model)
    if self.closed or not Catalog.id(model) or not self.field.tracker:owns(ticket) then return false end
    local token = self.queue:reserveProp(ticket.memberId)
    if not token then return false end
    local prop = {token = token, stage = "held"}
    self.props[ticket] = prop
    local ok, identity = pcall(self.field.adapter.createProp, model)
    if ok and identity == false then
        self.queue:releaseProp(ticket.memberId, token)
        self.props[ticket] = nil
        return false
    end
    if not ok or type(identity) ~= "string" or identity == "" then return false end
    prop.identity = identity
    if self.field:read(ticket, "propState", identity) ~= "owned" then return false end
    prop.stage = "owned"
    if not self.field:perform(ticket, "attach", identity) then return false end
    prop.stage = "attached"
    return true
end

function Wardrobe:detach(ticket)
    local prop = self.props[ticket]
    if not prop or prop.stage == "held" then return false end
    local state = self.field:read(ticket, "propState", prop.identity)
    if prop.stage == "retiring" then
        if state ~= "missing" then return false end
        self.props[ticket] = nil
        return self.queue:releaseProp(ticket.memberId, prop.token)
    end
    if state ~= prop.stage then return false end
    if state == "attached" then
        if not self.field:perform(ticket, "detach", prop.identity) then return false end
        prop.stage = "owned"
        return false
    end
    if not self.field:perform(ticket, "retireProp", prop.identity) then return false end
    prop.stage = "retiring"
    return false
end

-- Drain before retiring the peds. Each call advances a prop by at most one
-- confirmed step. A sealed tracker cannot dispatch cleanup into another save.
function Wardrobe:close()
    self.closed = true
    for _, job in pairs(self.pending) do self:cancel(job) end
    for ticket in pairs(self.props) do self:detach(ticket) end
    return next(self.props) == nil and next(self.held) == nil
end

return table.freeze(Wardrobe)

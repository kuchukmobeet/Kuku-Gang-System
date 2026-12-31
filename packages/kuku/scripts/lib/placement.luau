local G = require("@/geometry")
local Records = require("@/records")
local Catalog = require("@/catalog")
local Placement = {}
Placement.__index = Placement

function Placement.new(limit)
    assert(Records.integer(limit))
    return setmetatable({limit = limit, count = 0, bindings = {}, cursor = nil}, Placement)
end

-- Binding tokens survive pending, roaming and uncertain states. A late
-- acknowledgement cannot retire a newer binding for the same member.
function Placement:update(ticket, status)
    local binding = self.bindings[ticket.memberId]
    if not binding or binding.ticket ~= ticket then return false end
    if status == "departed" or status == "failed" then
        if status == "failed" and binding.status ~= "pending" and binding.status ~= "uncertain" then return false end
        self.bindings[ticket.memberId] = nil
        self.count -= 1
    elseif status == "active" or status == "uncertain" or status == "retiring" then
        binding.status = status
    else
        return false
    end
    return true
end

function Placement:used(territoryId, anchorId, residentsOnly)
    local count = 0
    for _, binding in pairs(self.bindings) do
        local ticket = binding.ticket
        if ticket.territoryId == territoryId and (not anchorId or ticket.anchorId == anchorId)
            and not (residentsOnly and ticket.preview) then
            count += 1
        end
    end
    return count
end

local function allowed(pool, member)
    if not pool or pool == "inherit_faction" then return true end
    for _, pair in ipairs(pool) do
        if member.model == pair.model and member.lookId == pair.lookId then return true end
    end
    return false
end

local function candidates(self, def, member)
    local choices = {}
    for _, a in ipairs(def.spawnAnchors) do
        if a.enabled ~= false and a.weight > 0 and allowed(a.allowedLooks, member) then
            local used = self:used(def.id, a.id)
            if used < a.capacity then
                table.insert(choices, {anchor = a, rank = (used + 1) / a.weight})
            end
        end
    end
    table.sort(choices, function(a, b)
        if a.rank == b.rank then return a.anchor.id < b.anchor.id end
        return a.rank < b.rank
    end)
    return choices
end

-- The center comes first, followed by a ring of seven bounded offsets.
local function sample(a, attempt)
    local p, r = a.position, a.radius or 0
    if attempt == 1 then return p end
    local angle = a.headingRadians + 2 * math.pi * (attempt - 2) / 7
    return table.freeze({p[1] + r * math.cos(angle), p[2] + r * math.sin(angle), p[3]})
end

function Placement.height(point, policy, observation, live)
    local status, z = "authored", point[3]
    if policy == "probe" then
        status = if observation then observation.status else "fallback"
        if status == "exact" or status == "approximate" then
            z = observation.z
        elseif status ~= "fallback" then
            return nil, "unknown-ground"
        end
    end
    if not G.finite(z) then return nil, "invalid-ground" end
    if live then
        if not observation or observation.ready == false or observation.ground ~= true or observation.status ~= "exact"
            or not G.finite(observation.z) or observation.z ~= z then return nil, "ground-unverified" end
        if observation.floor ~= true then return nil, "floor-unverified" end
        if observation.traversal ~= true then return nil, "path-unverified" end
    end
    return table.freeze({point[1], point[2], z}), status
end

local function checkPoint(self, request, a, point, probe)
    local b = request.def.boundary
    local observation
    if probe then
        local ok, result = pcall(probe, point, a, request.def)
        if not ok or type(result) ~= "table" then return nil, "unknown-ground" end
        observation = result
    end
    local position, status = Placement.height(point, a.groundPolicy, observation, request.live)
    if not position then return nil, status end
    if not G.context(b, position, b.interior) then return nil, "wrong-floor" end
    if a.access ~= "external" and not G.inside(b, position, b.interior) then return nil, "outside" end
    for _, binding in pairs(self.bindings) do
        local other = binding.ticket
        local gap = math.max(a.spacing or 1, other.spacing)
        local dz = position[3] - other.position[3]
        local distance = G.distance(position, other.position)
        if distance ^ 2 + dz ^ 2 < gap ^ 2 then return nil, "spacing" end
    end
    return position, status
end

local function reserve(self, request, member, probe)
    local def = request.def
    if self.count >= self.limit then return nil, "global-cap" end
    if self:used(def.id) >= def.population.max then return nil, "territory-cap" end
    if not allowed(def.population.modelPool, member) then return nil, "incompatible-look" end
    local choices = candidates(self, def, member)
    local attempts, reason = 0, "no-anchor"
    local prefer = G.inside(def.boundary, member.savedPosition, def.boundary.interior) and probe ~= nil
    for pass = if prefer then 0 else 1, 8 do
        for _, choice in ipairs(choices) do
            local a = choice.anchor
            if pass > 1 and (a.radius or 0) == 0 then continue end
            if attempts == 8 then return nil, reason end
            attempts += 1
            local point, status = checkPoint(self, request, a, if pass == 0 then member.savedPosition else sample(a, pass), probe)
            if point then
                local ticket = table.freeze({
                    sessionId = request.sessionId,
                    conflictId = request.conflictId, conflictGeneration = request.conflictGeneration,
                    territoryId = def.id, anchorId = a.id, memberId = member.id, preview = member.preview == true,
                    position = point, height = status, headingRadians = a.headingRadians, spacing = a.spacing or 1,
                })
                self.bindings[member.id] = {ticket = ticket, status = "pending"}
                self.count += 1
                return ticket
            end
            reason = status
        end
    end
    return nil, reason
end

-- Inputs are compiled definitions, current watcher results and logical members.
-- Each pass starts after the previous grant, even across ticks.
function Placement:allocate(requests, passes, probe, dispatch)
    assert(Records.integer(passes) and passes <= 8)
    local order, reports, tickets = {}, {}, {}
    for _, request in ipairs(requests) do
        local id, pop = request.def.id, request.def.population
        assert(not reports[id], "duplicate-territory")
        local target = request.target or pop.target
        assert(Records.integer(target) and target <= pop.max and target >= (pop.min or 0))
        local row = {request = request, waiting = {}, target = target, next = 1}
        local report = {unplaced = math.max(0, target - self:used(id, nil, true)), reasons = {}}
        reports[id] = report
        if not request.watch.ready then
            report.reasons.inactive = true
            continue
        end
        for _, member in ipairs(request.members) do
            assert(Catalog.id(member.id))
            if not self.bindings[member.id] then table.insert(row.waiting, member) end
        end
        table.sort(row.waiting, function(a, b) return a.id < b.id end)
        table.insert(order, row)
    end
    table.sort(order, function(a, b) return a.request.def.id < b.request.def.id end)
    local attempted = {}
    for _ = 1, passes do
        local start = 1
        for index, row in ipairs(order) do
            if self.cursor and row.request.def.id > self.cursor then start = index break end
        end
        local progress = false
        for i = 0, #order - 1 do
            local row = order[(start + i - 1) % #order + 1]
            local id = row.request.def.id
            local report = reports[id]
            if report.unplaced == 0 then continue end
            local member = row.waiting[row.next]
            row.next += 1
            if not member then report.reasons["no-eligible-member"] = true continue end
            if attempted[member.id] then report.reasons["duplicate-member"] = true continue end
            attempted[member.id] = true
            progress = true
            local ticket, issue = reserve(self, row.request, member, probe)
            if not ticket then report.reasons[issue] = true continue end
            self.cursor = id
            if dispatch then
                self.bindings[member.id].dispatched = row.request.live == true
                local ok, result = pcall(dispatch, ticket)
                if not ok or result ~= true then
                    if ok and result == false then
                        self:update(ticket, "failed")
                        report.reasons["dispatch-failed"] = true
                        continue
                    end
                    self:update(ticket, "uncertain")
                end
            end
            table.insert(tickets, ticket)
            if not ticket.preview then report.unplaced -= 1 end
        end
        if not progress or self.count >= self.limit then break end
    end
    for _, report in pairs(reports) do
        if report.unplaced > 0 then
            if self.count >= self.limit then report.reasons["global-cap"] = true end
            if next(report.reasons) == nil then report.reasons["pass-limit"] = true end
        end
    end
    return tickets, reports
end

return Placement

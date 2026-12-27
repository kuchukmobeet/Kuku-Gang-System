local Records = require("@/records")
local G = {}

function G.finite(n)
    return type(n) == "number" and math.abs(n) < math.huge
end

function G.nonnegative(n)
    return G.finite(n) and n >= 0
end

function G.point(p)
    return Records.list(p) and #p == 3 and G.finite(p[1]) and G.finite(p[2]) and G.finite(p[3])
end

function G.heading(n)
    return G.finite(n) and math.abs(n) <= 2 * math.pi
end

function G.distance(a, b)
    local dx, dy = a[1] - b[1], a[2] - b[2]
    return math.sqrt(dx * dx + dy * dy)
end

function G.heightOverlap(a, b)
    return math.max(a.minZ, b.minZ) <= math.min(a.maxZ, b.maxZ)
end

local function orientation(a, b, c)
    return (b[1] - a[1]) * (c[2] - a[2]) - (b[2] - a[2]) * (c[1] - a[1])
end

local function onEdge(a, b, p)
    return orientation(a, b, p) == 0 and p[1] >= math.min(a[1], b[1]) and p[1] <= math.max(a[1], b[1])
        and p[2] >= math.min(a[2], b[2]) and p[2] <= math.max(a[2], b[2])
end

local function intersects(a, b, c, d)
    if onEdge(a, b, c) or onEdge(a, b, d) or onEdge(c, d, a) or onEdge(c, d, b) then return true end
    return (orientation(a, b, c) > 0) ~= (orientation(a, b, d) > 0)
        and (orientation(c, d, a) > 0) ~= (orientation(c, d, b) > 0)
end

-- Polygon checks support authoring only. Runtime activation requires a circle.
function G.validate(boundary)
    if type(boundary) ~= "table" or not G.finite(boundary.minZ) or not G.finite(boundary.maxZ)
        or boundary.minZ > boundary.maxZ then return "invalid-height" end
    if boundary.type == "circle" then
        local c = boundary.center
        if not G.point(c) or c[3] < boundary.minZ or c[3] > boundary.maxZ then return "invalid-center" end
        if not G.finite(boundary.radius) or boundary.radius <= 0 then return "invalid-radius" end
        return nil
    end
    local v = boundary.vertices
    if boundary.type ~= "polygon" or not Records.list(v) or #v < 3 or #v > 32 then return "invalid-shape" end
    for _, p in ipairs(v) do
        if not Records.list(p) or #p ~= 2 or not G.finite(p[1]) or not G.finite(p[2]) then return "invalid-vertex" end
    end
    local area = 0
    for i, a in ipairs(v) do
        local b, c = v[i % #v + 1], v[(i + 1) % #v + 1]
        if a[1] == b[1] and a[2] == b[2] then return "empty-edge" end
        if onEdge(a, b, c) or onEdge(b, c, a) then return "overlapping-edge" end
        area += a[1] * b[2] - a[2] * b[1]
        for j = i + 2, #v do
            if (i ~= 1 or j ~= #v) and intersects(a, b, v[j], v[j % #v + 1]) then return "self-intersection" end
        end
    end
    if not G.finite(area) or area == 0 then return "invalid-area" end
    return nil
end

function G.context(boundary, point, interior)
    if not G.point(point) or (boundary.interior and interior == nil) then return nil end
    return point[3] >= boundary.minZ and point[3] <= boundary.maxZ
        and (boundary.interior == nil or boundary.interior == interior)
end

function G.inside(boundary, point, interior)
    local matches = G.context(boundary, point, interior)
    if not matches then return matches end
    if boundary.type == "circle" then return G.distance(boundary.center, point) <= boundary.radius end
    local v, inside = boundary.vertices, false
    for i, a in ipairs(v) do
        local b = v[i % #v + 1]
        if onEdge(a, b, point) then return true end
        if (a[2] > point[2]) ~= (b[2] > point[2]) then
            local x = a[1] + (point[2] - a[2]) * (b[1] - a[1]) / (b[2] - a[2])
            if x > point[1] then inside = not inside end
        end
    end
    return inside
end

-- One watch per territory/session. Emit a request once, never change owners here.
function G.observe(watch, def, point, nowMs, interior)
    local b, pop = def.boundary, def.population
    local context = G.context(b, point, interior)
    watch.ready = false
    if context == nil or b.type ~= "circle" or not Records.integer(nowMs)
        or (watch.lastMs and nowMs < watch.lastMs) then
        watch.outsideSince = nil
        return "unknown"
    end
    watch.lastMs = nowMs
    local distance = G.distance(b.center, point)
    if not watch.active then
        if context and distance <= pop.activationDistance then
            watch.active, watch.ready = true, true
            return "activate"
        end
        return "inactive"
    end
    if context and distance <= pop.deactivationDistance then
        watch.ready, watch.outsideSince = true, nil
        return "active"
    end
    watch.outsideSince = watch.outsideSince or nowMs
    if nowMs - watch.outsideSince >= pop.deactivationDelaySeconds * 1000 then
        watch.active, watch.outsideSince = false, nil
        return "retire"
    end
    return "grace"
end

return table.freeze(G)

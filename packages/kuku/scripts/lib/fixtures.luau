-- Single-user world fixtures. All observations are local to the current
-- physical world. No object handle or mutation operation enters a task.
local G = require("@/geometry")
local Records = require("@/records")
local Catalog = require("@/catalog")
local Fixtures = {}

function Fixtures.valid(f)
    if type(f) ~= "table" or not Catalog.id(f.model) or not G.heading(f.headingRadians)
        or not Catalog.id(f.scenario) then return false end
    for k in pairs(f) do
        if k ~= "model" and k ~= "headingRadians" and k ~= "scenario" then return false end
    end
    return true
end

local function near(a, b, limit)
    return G.point(a) and G.distance(a, b) <= limit and math.abs(a[3] - b[3]) <= limit
end

local function token(value)
    return type(value) == "string" and #value > 0 and #value <= 128
end

-- Pin the actual object lifetime AND its scenario point. Same model at the
-- same location after streaming is still a different physical reservation.
function Fixtures.read(object, s, epoch)
    local f = object.fixture
    if type(s) ~= "table" or getmetatable(s) or not epoch or s.epoch ~= epoch
        or not Records.integer(s.frame) or s.fresh ~= true or s.unique ~= true
        or s.existing ~= true or s.active ~= true or s.objectId ~= object.id
        or s.kind ~= object.expectedType or s.model ~= f.model or s.scenario ~= f.scenario
        or not token(s.identity) or not token(s.point) or s.occupant == nil
        or not near(s.position, object.position, 0.15) or not G.heading(s.headingRadians)
        or math.cos(s.headingRadians - f.headingRadians) < math.cos(math.rad(5))
        or not G.point(s.pointPosition) then return nil end
    return table.freeze({identity = s.identity, point = s.point, scenario = f.scenario,
        frame = s.frame, epoch = epoch, occupant = s.occupant,
        position = table.freeze(table.clone(s.pointPosition))})
end

function Fixtures.matches(a, b)
    return a and b and a.identity == b.identity and a.point == b.point and a.scenario == b.scenario
        and a.epoch == b.epoch and near(a.position, b.position, 0.15)
end

function Fixtures.aligned(sample, slot)
    return not slot.unaligned and near(sample.position, slot.position, 0.15)
end

-- Recheck immediately before issuing the NPC task. The adapter must also
-- compare on dispatch. Never acquire a new object by retrying a failed use.
function Fixtures.free(field, ticket, object, expected, slot)
    local raw = field:read(ticket, "fixture", object.id)
    local now = Fixtures.read(object, raw, field.tracker.epoch)
    return Fixtures.matches(now, expected) and now.frame >= expected.frame
        and now.occupant == false and Fixtures.aligned(now, slot)
end

-- A task acknowledgement is not evidence of use. Compare a separate NPC
-- observation with the point's occupancy on the same frame.
function Fixtures.using(sample, actor)
    local use = actor.sample.interaction
    return sample.occupant == actor.ticket and type(use) == "table"
        and use.task == actor.task and use.frame == sample.frame and use.point == sample.point
        and use.scenario == sample.scenario and use.identity == sample.identity
end

return table.freeze(Fixtures)

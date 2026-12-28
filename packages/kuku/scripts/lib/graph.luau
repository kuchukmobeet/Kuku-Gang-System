local Records = require("@/records")
local Catalog = require("@/catalog")
local Graph = {}

-- Revision 1 uses a context passed through the graph. Branches are selected
-- before admission, so a pinned instance never re-evaluates an old branch.
local registry = {}
for _, name in ipairs({"eligibility","roles","participant_reservation","timed_activity","progress",
    "effect","completion","cleanup","follow_up","parallel"}) do
    registry[name] = table.freeze({revision = 1, input = "context", output = "context", offscreen = true})
end
Graph.registry = table.freeze(registry)

function Graph.build(def, parameters, capabilities, mode)
    if type(def) ~= "table" or not Catalog.id(def.id) or not Records.integer(def.revision) or def.revision < 1
        or not Records.list(def.parameters) or not Records.list(def.components) or not Records.list(def.sequence)
        or #def.sequence < 1 or #def.sequence > 24 or type(parameters) ~= "table" then return nil, "invalid-graph" end
    if mode ~= "offscreen" or def.allowOffscreen ~= true then return nil, "unsupported-mode" end
    local required, byId, steps, used = {}, {}, {}, {}
    for _, k in ipairs(def.parameters) do
        if not Records.id(k) or required[k] or not Catalog.id(parameters[k]) then return nil, "invalid-parameter" end
        required[k] = true
    end
    for _, step in ipairs(def.components) do
        if type(step) ~= "table" or not Catalog.id(step.id) or byId[step.id] then return nil, "duplicate-step" end
        local spec = registry[step.type]
        if not spec or step.revision ~= spec.revision then return nil, "unknown-component" end
        if step.capability and not capabilities[step.capability] then return nil, "capability-missing" end
        if step.role and not (def.roles and def.roles[step.role]) then return nil, "missing-role" end
        if step.input and step.input ~= spec.input or step.output and step.output ~= spec.output then
            return nil, "incompatible-output"
        end
        if step.type == "parallel" and (not Records.list(step.branches) or #step.branches < 2 or #step.branches > 4
            or (step.join ~= "all" and step.join ~= "any")) then return nil, "invalid-join" end
        byId[step.id] = step
    end
    for _, id in ipairs(def.sequence) do
        local step = byId[id]
        if not step or used[id] then return nil, "cycle-or-missing" end
        used[id] = true
        if step.type == "parallel" then
            for _, branch in ipairs(step.branches) do
                if not byId[branch] or used[branch] or byId[branch].type == "parallel" then return nil, "cycle-or-missing" end
                used[branch] = true
            end
        end
        if not step.when or parameters[step.when] == true then table.insert(steps, id) end
    end
    if #steps == 0 or byId[steps[#steps]].type ~= "completion" then return nil, "missing-completion" end
    return Records.capture({id = def.id, revision = def.revision, steps = steps, components = byId,
        interruptible = def.interruptionPolicy == "suspend_then_revalidate"})
end

function Graph.replace(graph, current, step)
    local index = table.find(graph.steps, step.id)
    local spec = registry[step.type]
    if not index or index <= current or not spec or step.revision ~= spec.revision
        or step.input and step.input ~= spec.input or step.output and step.output ~= spec.output
        or step.type == "parallel" or step.capability or step.role or step.when
        or (index == #graph.steps and step.type ~= "completion") then return nil, "locked-step" end
    local copy = table.clone(graph)
    copy.components = table.clone(graph.components)
    copy.components[step.id] = step
    return Records.capture(copy)
end

function Graph.join(step, finished)
    local count = 0
    for _, branch in ipairs(step.branches) do
        if finished[branch] then count += 1 end
    end
    return count == #step.branches or (step.join == "any" and count > 0)
end

return table.freeze(Graph)

local Records = require("@/records")
local Factions = require("@/factions")
local Appearance = require("@/appearance")
local UI = {}
UI.__index = UI

function UI.new(world, host)
    return setmetatable({
        world = world, host = host, queue = {}, view = world.state, ticks = 0,
        appearance = Appearance.new(world, 0),
    }, UI)
end

local function editable(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for key, item in pairs(value) do copy[key] = editable(item) end
    return copy
end

function UI:editFaction(id, initial)
    if self.pendingDraft then return false, "pending" end
    if Factions.builtins[id] then return false, "read-only" end
    local source = Factions.find(self.view, id) or initial
    if not source or source.id ~= id then return false, "missing-faction" end
    self.draft = editable(source)
    self.base = Factions.command(self.view, "save", id)
    self.issue = nil
    return true
end

function UI:saveFaction()
    if self.pendingDraft or not self.draft then return false, "draft-unavailable" end
    local request = table.clone(self.base)
    request.draft = self.draft
    local ok, reason = self:enqueue(request)
    if ok then self.pendingDraft = self.queue[#self.queue] else self.issue = reason end
    return ok, reason
end

-- Early sandbox controls use the documented menu widgets only.
function UI:factionMenu(ui)
    ui.text("Factions (in memory)")
    if self.issue then ui.text(self.issue) end
    if self.pendingDraft then ui.text("Saving draft") return end
    if self.draft then
        ui.text(self.draft.name)
        for _, model in ipairs(self.draft.models) do
            ui.text(model.model .. " / " .. model.verification .. " / Offline only")
            if ui.slider_float then
                local value, changed = ui.slider_float("Weight " .. model.model, model.weight, 0, 100)
                if changed then model.weight = value end
            end
        end
        if ui.button("Save faction") then self:saveFaction()
        elseif ui.button("Cancel edits") then self.draft, self.issue = nil, nil end
        return
    end
    for id, def in pairs(Factions.builtins) do
        ui.text(def.name .. " / Untested / Offline only")
        ui.text(def.description)
        if ui.button("Duplicate " .. def.name) then
            local _, reason = self:enqueue(Factions.command(self.view, "duplicate", id))
            self.issue = reason
        end
    end
    for id, row in pairs(self.view.records) do
        if row.kind == "faction" and ui.button("Edit " .. row.data.name .. " (" .. id .. ")") then
            self:editFaction(id)
        end
    end
end

function UI:enqueue(command)
    if #self.queue >= 16 then return false, "queue-full" end
    local copy, reason = Records.capture(command)
    if not copy then return false, reason end
    table.insert(self.queue, copy)
    return true
end

function UI:menu(render)
    return render(self.view, function(command) return self:enqueue(command) end)
end

function UI:tick(seconds)
    self.ticks += 1
    self.world:advance(seconds, self.host:playing())
    for _ = 1, math.min(4, #self.queue) do
        local request = table.remove(self.queue, 1)
        local ok, reason = self.world:apply(request)
        if request == self.pendingDraft then
            self.pendingDraft = nil
            if ok then self.draft, self.issue = nil, nil else self.issue = reason end
        end
        if not ok then self.host:report(reason) end
    end
    self.view = self.world.state
end

return UI

local Records = require("@/records")
local Factions = require("@/factions")
local Appearance = require("@/appearance")
local Territories = require("@/territories")
local Profiles = require("@/profiles")
local Members = require("@/members")
local Conflicts = require("@/conflicts")
local Events = require("@/events")
local Decisions = require("@/decisions")
local Workshop = require("@/workshop")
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
    self.originalDraft = editable(source)
    self.base = Factions.command(self.view, "save", id)
    self.issue = nil
    return true
end

function UI:editTerritory(id, template)
    if self.pendingDraft then return false, "pending" end
    if Territories.builtins[id] then return false, "read-only" end
    local row = self.view.records[id]
    if row and row.kind ~= "territory" then return false, "occupied-id" end
    local source = if row then row.data else template
    if not source then return false, "missing-territory" end
    self.draft = editable(source)
    self.draft.id = id
    if not row then self.draft.revision = 1 end
    self.base = Territories.command(self.view, self.draft)
    self.originalDraft = editable(self.draft)
    self.issue = nil
    return true
end

function UI:saveDraft()
    if self.pendingDraft or not self.draft then return false, "draft-unavailable" end
    local request = table.clone(self.base)
    request.draft = self.draft
    local ok, reason = self:enqueue(request)
    if ok then self.pendingDraft = self.queue[#self.queue] else self.issue = reason end
    return ok, reason
end

function UI:saveFaction()
    if not self.base or self.base.action ~= "save" then return false, "wrong-draft" end
    return self:saveDraft()
end

function UI:territoryMenu(ui)
    ui.text("Territories (in memory, unverified)")
    if self.draft then
        local d = self.draft
        ui.text(d.name .. " / Initial faction " .. d.factionId)
        if ui.slider_float then
            local value, changed = ui.slider_float("Radius", d.boundary.radius, 1, d.population.activationDistance)
            if changed then d.boundary.radius = value end
        end
        if ui.slider_int then
            local p = d.population
            if p.composition then
                local total = 0
                for _, item in ipairs(p.composition) do
                    local value, changed = ui.slider_int("Count " .. item.memberTypeId, item.count, 0, p.max)
                    if changed then item.count = value end
                    total += item.count
                end
                p.target = total
            else
                local value, changed = ui.slider_int("Target", p.target, p.min or 0, p.max)
                if changed then p.target = value end
            end
        end
        local capacity, overlaps = Territories.warnings(self.view, d)
        ui.text("Anchor capacity " .. capacity .. " / Target " .. d.population.target)
        if capacity < d.population.target then ui.text("Insufficient anchor capacity") end
        for _, id in ipairs(overlaps) do ui.text("Activation overlaps " .. id) end
        for id, row in pairs(self.view.records) do
            if row.kind == "faction" and ui.button("Initial owner " .. id) then d.factionId = id end
        end
        Workshop.territory(self,ui)
        if ui.button("Save territory") then Workshop.cancel(self) self:saveDraft()
        elseif ui.button("Cancel territory") then Workshop.cancel(self) self.draft, self.issue = nil, nil end
        return
    end
    for id, template in pairs(Territories.builtins) do
        if ui.button("Duplicate " .. template.name) then
            local serial = 1
            while self.view.records[id .. "_" .. serial] do serial += 1 end
            self:editTerritory(id .. "_" .. serial, template)
        end
    end
    for id, row in pairs(self.view.records) do
        if row.kind == "territory" and ui.button("Edit territory " .. id) then self:editTerritory(id) end
    end
end

-- Seed an editable pair from a custom faction's first selectable model.
-- The normal patch transaction still validates local restrictions on the tick.
function UI:regulars(site)
    local def = Factions.find(self.view, site.factionId)
    local model
    for _, candidate in ipairs(def.models) do
        if candidate.weight > 0 and candidate.verification ~= "unavailable" then model = candidate break end
    end
    if not model then return false, "no-eligible-look" end
    local key = def.id .. "_regular"
    local patch = {
        schemaVersion = 1,
        npcPresets = {{id = key, name = def.name .. " look", revision = 1, model = model.model,
            lookId = model.defaultLookId}},
        aiTypes = {{id = key, name = def.name .. " AI", revision = 1}},
        factionPatch = {id = def.id, expectedRevision = def.revision, memberTypes = {
            {id = "regular", name = "Regular", npcPresetId = key, aiTypeId = key},
        }},
        territoryPatch = {id = site.id, expectedRevision = site.revision,
            composition = {{memberTypeId = "regular", count = site.population.target}}},
    }
    return self:enqueue(Members.command(self.view, "member-patch", site.id, {patch = patch}))
end

function UI:memberMenu(ui)
    ui.text("Member types / Offline")
    for id, row in pairs(self.view.records) do
        if row.kind == "territory" then
            local faction = self.view.records[row.data.factionId]
            if faction and not faction.data.memberTypes and not row.data.population.composition
                and ui.button("Create regulars " .. id) then
                local _, reason = self:regulars(row.data)
                self.issue = reason
            end
        elseif row.kind == "faction" then
            for _, item in ipairs(row.data.memberTypes or {}) do
                local visual = Profiles.get(self.view, "visual", item.npcPresetId)
                local ai = Profiles.get(self.view, "ai", item.aiTypeId)
                ui.text(row.data.name .. " / " .. item.name)
                if visual and ai then
                    ui.text(visual.name .. " / " .. visual.model .. " / " .. visual.lookId)
                    ui.text(ai.name .. " / " .. ai.behaviorProfileId .. " / Accuracy disabled")
                    if ai.maxHealth then
                        ui.text("Initial " .. ai.initialHealth .. " / Maximum " .. ai.maxHealth)
                    else
                        ui.text("Health inherited")
                    end
                else
                    ui.text("Missing profile")
                end
            end
        end
    end
end

-- Early sandbox controls use the documented menu widgets only.
function UI:factionMenu(ui)
    if self.issue then ui.text(self.issue) end
    if self.pendingDraft then ui.text("Saving draft") return end
    if self.draft and self.base.action=="profile-save" then return Workshop.profile(self,ui) end
    if self.draft and self.base.action == "territory-save" then return self:territoryMenu(ui) end
    ui.text("Factions (in memory)")
    if self.draft then
        ui.text(self.draft.name)
        for _, model in ipairs(self.draft.models) do
            ui.text(model.model .. " / " .. (model.verification or "untested") .. " / Offline only")
            if ui.slider_float then
                local value, changed = ui.slider_float("Weight " .. model.model, model.weight, 0, 100)
                if changed then model.weight = value end
            end
        end
        if Workshop.faction(self,ui) and ui.button("Save faction") then self:saveFaction()
        elseif ui.button("Cancel edits") then self.draft, self.issue = nil, nil end
        return
    end
    Workshop.menu(self,ui)
    if self.draft or self.tab=="Inspector" or self.tab=="Automation" then return end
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
            return
        end
    end
    self:territoryMenu(ui)
    if not self.draft then self:memberMenu(ui) end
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

function UI:slotMenu(ui)
    local slots = self.slots
    if not slots then return true end
    ui.text("Both checkpoint banks share one file. Back it up before recovery.")
    ui.text(slots.status)
    if slots.world then
        ui.text(slots.name .. " / " .. self.view.worldId .. " / checkpoint " .. slots.sequence)
        if slots:isDirty() then ui.text("Unsaved changes") end
    end
    if self.slotRequest or not ui.button then return false end
    if slots.transition and slots.suspended then
        ui.text("Waiting for evidence that the previous game world closed safely.")
        return false
    end
    local function button(label, action, id)
        if not self.slotRequest and ui.button(label) then self.slotRequest = {action = action, id = id} end
    end
    if slots.suspended then
        if slots.world then button("Resume selected world", "resume") end
        button("Refresh slots", "scan")
        for id in pairs(slots.worlds) do button("Open " .. id, "open", id) end
        button("Create new world", "create", "Kuku world")
        return false
    end
    button("Save now", "flush")
    button("Suspend or switch", "suspend")
    return not self.slotRequest
end

local function adoptWorld(self)
    if not self.slots.world or self.world == self.slots.world then return end
    self.world = self.slots.world
    self.view = self.world.state
    self.appearance = Appearance.new(self.world, 0)
    self.queue, self.pendingDraft, self.draft, self.base, self.issue = {}, nil, nil, nil, nil
    self.policy,self.conflict,self.lastFailure,self.tab,self.replay,self.step=nil,nil,nil,nil,nil,nil
    self.originalDraft = nil
end

function UI:tick(seconds)
    self.ticks += 1
    if self.slots and self.slots.transition then
        local recovered, status = self.slots.transition:step()
        if status ~= "watching" then
            self.slotRequest, self.step = nil, nil
            Workshop.cancel(self)
            if recovered then adoptWorld(self) else self.slots.status = status end
            return
        end
    end
    Workshop.tick(self)
    if self.slots then
        local request = self.slotRequest
        if request then
            self.slotRequest = nil
            Workshop.cancel(self)
            self.slots[request.action](self.slots, request.id)
            adoptWorld(self)
            return
        end
        if self.slots.suspended then return end
        self.slots:tick()
    end
    local playing=self.host:playing()
    if self.step and not self.host.api.isPlaying then playing,seconds=true,self.step end
    self.step=nil
    for _ = 1, math.min(4, #self.queue) do
        local request = table.remove(self.queue, 1)
        local ok, reason = self.world:apply(request)
        if request == self.pendingDraft then
            self.pendingDraft = nil
            if ok then self.draft, self.issue = nil, nil else self.issue = reason end
        elseif request.action == "member-patch" and not ok then
            self.issue = reason
        end
        if not ok then self.lastFailure=reason self.host:report(reason) end
    end
    self.world:advance(seconds,playing)
    local ok, reason = self.world:reconcileNext()
    if not ok then self.host:report(reason) end
    local _, issue = Conflicts.pump(self.world, 2)
    if issue then self.host:report(issue) end
    local _, eventIssue = Events.pump(self.world, 2)
    if eventIssue then self.host:report(eventIssue) end
    if playing then
        local before=self.world.state
        local count, problem = Decisions.pump(self.world, 1)
        if count>0 then
            for id,d in pairs(before.pendingDecisions) do
                local trace=self.world.state.pendingDecisions[id].trace
                if trace and trace~=d.trace then self.replay={state=before,id=id,trace=trace} end
            end
        end
        if problem then self.host:report(problem) end
    end
    self.view = self.world.state
end

return UI

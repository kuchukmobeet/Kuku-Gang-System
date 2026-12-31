local Storage = require("@/storage")
local Checkpoint = require("@/checkpoint")
local World = require("@/world")
local Records = require("@/records")
local Transition = require("@/transition")
local Conflicts = require("@/conflicts")
local Slots = {}
Slots.__index = Slots

function Slots.new(api, report, clock, support)
    return setmetatable({
        api = api, report = report, now = clock or function() return 0 end, support = support,
        status = "select-world", worlds = {}, suspended = true, accepted = 0,
    }, Slots)
end

function Slots:fail(reason)
    self.status = reason
    if self.report then pcall(self.report, reason) end
    return false, reason
end

function Slots:scan()
    local sizes, issue = Storage.scan(self.api)
    if not sizes then return self:fail(issue) end
    local worlds = {}
    for key in pairs(sizes) do
        local id = key:match("^kuku_([%w_-]+)_[AB]$")
        if id then worlds[id] = true end
    end
    self.sizes, self.worlds = sizes, worlds
    if not self.world and not next(worlds) then self.status = "empty-or-unreadable" end
    return true
end

-- Kept outside serializable state. Even a suspend/resume entirely between
-- two physical ticks must invalidate the previous association.
local function detach(world)
    if not world then return end
    world.suspended = true
    world.physicalBlocked = true
    world.physicalEpoch = table.freeze({})
end

function Slots:suspend()
    self.suspended = true
    detach(self.world)
    self.status = "association-unknown"
end

function Slots:activate(world, name, bank, sequence, status)
    if self.transition then return false, "transition-locked" end
    local id = world.state.worldId
    detach(self.world)
    self.world, self.name, self.bank, self.sequence = world, name, bank, sequence
    self.suspended, self.status = false, status
    self.attempts, self.age, self.dirty = 0, 0, bank == nil or status == "migrated"
    self.saved = if self.dirty then nil else world.state
    self.worlds[id] = true
    self.claims = {}
    for memberId, row in pairs(world.state.records) do
        if row.kind == "resident" and row.data.claim then self.claims[memberId] = row.data.claim end
    end
    world.physicalBlocked = bank ~= nil
    world.admit = function(state)
        if self.world ~= world or self.suspended then return false, "inactive-world" end
        local candidate, size = Checkpoint.pack(state, name, self.sequence + 1)
        if not candidate then return self:fail(size) end
        local total, issue = Storage.fit(self.sizes, id, size.bytes)
        if not total then return self:fail(issue) end
        return true
    end
    world:subscribe(function(_, state)
        if self.world == world then
            self.dirty = true
            self.attempts = 0
        end
    end)
    return true
end

function Slots:create(name, seed)
    if self.transition then return false, "transition-locked" end
    if self:isDirty() then return self:fail("save-before-switch") end
    self:suspend()
    if not self:scan() then return false, self.status end
    local n = 1
    while self.worlds["world_" .. n] do n += 1 end
    local id = "world_" .. n
    local world = World.new(id, seed or 42, self.report, self.support)
    local bank, size = Checkpoint.pack(world.state, name, 1)
    if not bank then return self:fail(size) end
    local total, issue = Storage.fit(self.sizes, id, size.bytes)
    if not total then return self:fail(issue) end
    return self:activate(world, name, nil, 0, "new-unsaved")
end

local function loadBank(self, id)
    if not self.api or not self.api.get then return self:fail("storage-unavailable") end
    local best, degraded, migrated
    for _, side in ipairs({"A", "B"}) do
        local ok, bank = pcall(self.api.get, Storage.key(id, side))
        if not ok then return self:fail("store-unreadable") end
        if bank ~= nil then
            local state, issue = Checkpoint.unpack(bank, id, self.support)
            if issue == "newer-schema" then return self:fail(issue) end
            if not state then
                degraded = true
            elseif best and bank.checkpointSeq == best.value.checkpointSeq then
                if not Storage.same(bank, best.value) then return self:fail("conflicting-sequence") end
            elseif not best or bank.checkpointSeq > best.value.checkpointSeq then
                best = {side = side, value = bank, state = state}
                migrated = bank.schemaVersion < Checkpoint.version
            end
        end
    end
    if not best then return self:fail(if degraded then "no-valid-bank" else "empty-or-unreadable") end
    if not self:scan() then return false, self.status end
    local world = World.reopen(best.state, self.report, self.support)
    local status = if migrated then "migrated" elseif degraded then "fallback" else "loaded"
    return {world=world, value=best.value, side=best.side, status=status}
end

function Slots:open(id)
    if self.transition then return false, "transition-locked" end
    if not Records.id(id) then return self:fail("invalid-slot") end
    if self:isDirty() then return self:fail("save-before-switch") end
    self:suspend()
    local candidate, issue = loadBank(self, id)
    if not candidate then return false, issue end
    return self:activate(candidate.world, candidate.value.name, candidate.side,
        candidate.value.checkpointSeq, candidate.status)
end

-- Opt-in for a host that can supply physical lifecycle evidence. Recovery
-- never writes a checkpoint and never discards a dirty world to switch saves.
function Slots:watchTransition(tracker, provider)
    local function stage()
        local expected = Checkpoint.pack(self.saved, self.name, self.sequence)
        if not expected then return nil end
        local candidate = loadBank(self, self.world.state.worldId)
        if not candidate or candidate.side ~= self.bank or candidate.status ~= "loaded"
            or not Storage.same(expected, candidate.value) then return nil end
        candidate.world.physicalBlocked = true
        candidate.original = candidate.world.state
        local ids = {}
        for id, c in pairs(candidate.original.conflictCursors) do
            if c.mode == "live" or c.mode == "capturing" or c.mode == "restoring" or c.cutoff then
                table.insert(ids, id)
            end
        end
        table.sort(ids)
        -- Physical presence from the old world is invalid. Use normal
        -- conflict transitions so event ownership and elapsed time reconcile.
        -- Never assume the new player is already inside the old territory.
        if #ids > 0 then
            local index = 1
            candidate.prepare = function()
                local world, id = candidate.world, ids[index]
                if not id then
                    local current = loadBank(self, self.world.state.worldId)
                    if not current or current.side ~= self.bank or current.status ~= "loaded"
                        or not Storage.same(expected, current.value) then return nil end
                    return true
                end
                local c = world.state.conflictCursors[id]
                local op = if c.mode == "live" then "exit"
                    elseif c.mode == "capturing" and not c.returnMs then "settle" else "leave"
                local cmd = Conflicts.command(world.state, id, op, {sustained=true, settled=true})
                if not world:apply(cmd) then return nil end
                if world.state.conflictCursors[id].mode ~= "capturing" then index += 1 end
                return false
            end
        end
        return candidate
    end
    local function install(candidate)
        self:activate(candidate.world, candidate.value.name, candidate.side,
            candidate.value.checkpointSeq, "recovered")
        self.world.physicalBlocked = false
        self.saved = candidate.original
    end
    return Transition.bind(self, tracker, provider, stage, install)
end

function Slots:isDirty()
    return self.world ~= nil and (self.dirty or self.saved ~= self.world.state)
end

-- Tick only. No unload writes. A successful readback proves in-session acceptance.
function Slots:flush()
    if self.transition and not self.transition:continuous() then return false, "transition-locked" end
    if self.suspended or not self.world then return self:fail("inactive-world") end
    if not self:isDirty() then return true end
    self.dirty, self.age, self.attempts = true, 0, self.attempts + 1
    local state = self.world.state
    local bank, size = Checkpoint.pack(state, self.name, self.sequence + 1)
    if not bank then return self:fail(size) end
    if not self:scan() then return false, self.status end
    local total, issue = Storage.fit(self.sizes, state.worldId, size.bytes)
    if not total then return self:fail(issue) end
    local side = if self.bank == "A" then "B" else "A"
    local key = Storage.key(state.worldId, side)
    if self.transition and not self.transition:continuous() then return false, "transition-locked" end
    local started = self.now()
    local ok, written = pcall(self.api.set, key, bank)
    local elapsed = self.now() - started
    self.metrics = {writeMs = elapsed, bytes = size.bytes, nodes = size.nodes, reserved = total}
    if not ok then return self:fail("write-threw") end
    if written ~= true then return self:fail("write-refused") end
    local read, value = pcall(self.api.get, key)
    if self.transition and not self.transition:continuous() then return false, "transition-locked" end
    if not read or not Storage.same(bank, value) then return self:fail("readback-failed") end
    self.sizes[key] = size.bytes
    self.saved, self.sequence, self.bank = state, bank.checkpointSeq, side
    self.accepted, self.attempts, self.dirty = self.accepted + 1, 0, false
    self.status = "accepted-in-session"
    return true
end

function Slots:tick()
    if self.suspended or not self:isDirty() or self.attempts >= 3 then return end
    self.age += 1
    if self.age >= (if self.dirty then 8 else 120) then self:flush() end
end

function Slots:resume()
    if self.transition then return false, "transition-locked" end
    if not self.world then return self:fail("select-world") end
    self.world.suspended, self.suspended, self.status = false, false, "resumed"
    return true
end

return Slots

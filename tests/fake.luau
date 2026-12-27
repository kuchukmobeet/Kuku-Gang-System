-- Manual steps make late arrivals reproducible, including replies after cancel.
local Fake = {}
Fake.__index = Fake

function Fake.new()
    local self = setmetatable({
        calls = 0, writes = {}, pending = {}, slots = {}, store = {},
        now = 0, playing = true, observation = "unknown",
    }, Fake)
    self.api = {
        on_tick = function(fn) self.tick = fn end,
        isPlaying = function()
            if self.failOnce then
                self.failOnce = false
                error("injected failure")
            end
            return self.playing
        end,
        ui = {
            available = function() return true end,
            on_menu = function(fn) self.menu = fn end,
            window = function(_, render) render() end,
            text = function(text) self.lastText = text end,
        },
        storage = {
            get = function(key) return self.store[key] end,
            set = function(key, value)
                if self.full then error("storage full") end
                self.store[key] = value
                return true
            end,
        },
        native = {
            read = function()
                self.calls += 1
                return self.observation
            end,
            write = function(slot, owner, value)
                self.calls += 1
                local accepted = owner ~= nil and self.slots[slot] == owner
                table.insert(self.writes, {slot = slot, owner = owner, value = value, accepted = accepted})
                return accepted
            end,
        },
    }
    return self
end

function Fake:reserve(slot)
    if self.slots[slot] then return nil end
    local token = {}
    self.slots[slot] = token
    return token
end

function Fake:cancel(slot, token)
    if self.slots[slot] == token then self.slots[slot] = nil end
end

function Fake:after(delay, callback)
    table.insert(self.pending, {due = self.now + delay, run = callback})
end

function Fake:step()
    self.now += 1
    local batch = self.pending
    self.pending = {}
    for _, item in ipairs(batch) do
        if item.due <= self.now then item.run() else table.insert(self.pending, item) end
    end
end

return Fake

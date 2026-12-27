local Records = require("@/records")
local UI = {}
UI.__index = UI

function UI.new(world, host)
    return setmetatable({
        world = world, host = host, queue = {}, view = world.state, ticks = 0,
    }, UI)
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
        local ok, reason = self.world:apply(table.remove(self.queue, 1))
        if not ok then self.host:report(reason) end
    end
    self.view = self.world.state
end

return UI

local Host = require("@/host")
local World = require("@/world")
local UI = require("@/ui")
local Slots = require("@/slots")

local host = Host.new(vise)
local world = World.new("sandbox", 42, function(code) host:report(code) end)
local app = UI.new(world, host)
app.slots = Slots.new(vise.storage, function(code) host:report(code) end, vise.perf and vise.perf.now_ms)
app.slotRequest = {action = "scan"}
world.suspended = true
if host:attach(app) then
    host:report("ready")
else
    host:report("tick-unavailable")
end

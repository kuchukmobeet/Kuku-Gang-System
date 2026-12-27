local Host = require("@/host")
local World = require("@/world")
local UI = require("@/ui")
local Checkpoint = require("@/checkpoint")

local host = Host.new(vise)
local world = World.new("sandbox", 42, function(code) host:report(code) end)
local app = UI.new(world, host)
if host:attach(app) then
    host:report("ready")
else
    host:report("tick-unavailable")
end

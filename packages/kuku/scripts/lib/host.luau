-- Keep all host interaction here, including optional UI bridge calls.
local Host = {}
Host.__index = Host

function Host.new(api)
    local self = setmetatable({api = api, diagnostics = {}}, Host)
    local caps = {}
    local function check(name, available, reason)
        caps[name] = table.freeze({
            available = available == true,
            reason = if available == true then nil else reason,
        })
    end
    local storage = api.storage
    check("storage", storage ~= nil and type(storage.get) == "function" and type(storage.set) == "function",
        "storage get/set unavailable")
    check("time", type(api.on_tick) == "function", "tick deltas unavailable")
    check("coordinates", false, "coordinate readback unverified")
    check("spawning", false, "creation identity unverified")
    check("appearance", false, "outfit application unverified")
    check("tasks", false, "task ownership unverified")
    local ui = api.ui
    local ready = false
    if ui and type(ui.available) == "function" and type(ui.on_menu) == "function"
        and type(ui.window) == "function" and type(ui.text) == "function" then
        local ok, active = self:call("ui-probe", ui.available)
        ready = ok and active == true
    end
    check("ui", ready, "menu bridge unavailable")
    self.capabilities = table.freeze(caps)
    return self
end

function Host:report(code)
    if #self.diagnostics == 16 then table.remove(self.diagnostics, 1) end
    table.insert(self.diagnostics, code)
    if self.api.log then pcall(self.api.log, "kuku " .. code) end
end

function Host:call(label, fn, ...)
    local ok, result, detail = pcall(fn, ...)
    if not ok then
        self:report(label .. "-failed")
        return false, "host-error"
    end
    return true, result, detail
end

function Host:playing()
    -- An integration adapter must positively confirm the game is advancing.
    if not self.api.isPlaying then return nil end
    local ok, result = self:call("playing", self.api.isPlaying)
    if ok then return result end
    return nil
end

function Host:attach(app)
    local ui = self.api.ui
    if self.capabilities.ui.available then
        self:call("menu-register", ui.on_menu, function()
            self:call("menu", ui.window, "Kuku Gang System", function()
                app:menu(function(view)
                    if not app:slotMenu(ui) then return end
                    ui.text("World revision " .. tostring(view.worldRevision))
                    ui.text("World time (ms) " .. tostring(view.clock.worldTimeMs))
                    if type(ui.button) == "function" then app:factionMenu(ui) end
                end)
            end)
        end)
    end
    if self.capabilities.time.available then
        return self:call("tick-register", self.api.on_tick, function(seconds)
            app:tick(seconds)
        end)
    end
    return false
end

return Host

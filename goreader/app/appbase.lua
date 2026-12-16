--[[
    goreader/app/appbase.lua - what every app of the home menu does the same way. An app says
        App.go_home = AppBase.go_home       (leaving the app goes to the home screen it was opened from)
        App.storage = AppBase.storage       (the game library, found once and kept; tests put their own in self._storage)
--]]
local Env = require("goreader.app.env")

local AppBase = {}

function AppBase.go_home(self) if self.home then self.home() end end

function AppBase.storage(self)
    if not self._storage then self._storage = Env.storage() end
    return self._storage
end

return AppBase

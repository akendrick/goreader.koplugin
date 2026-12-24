--[[
    goreader/services/settings.lua - user settings and saved sign-ins.

    * One JSON file in the library (settings.json); every value is checked
      against a schema, so a hand-edited or damaged file can never put the
      app in a state it cannot display.
    * A damaged file is kept as settings.json.bad and defaults are used.
    * Sign-ins (the Dragon Go Server and OGS passwords, which both services need
      for every login) are kept apart from the settings, in a file in KOReader's own
      settings folder (a hidden folder, so it is not listed as a book or a file in
      KOReader). An older secrets.json in the GOReader folder is moved there and
      wiped.
    * Online games always ask for CONFIRM MOVE; that is not a setting.
--]]

local json = require("goreader.services.json")
local QM   = require("goreader.core.quick_messages")

local Settings = {}
Settings.__index = Settings

local function enum(...)
    local set = {}
    for _, v in ipairs({ ... }) do set[v] = true end
    return function(v) return set[v] == true end
end

local function int_between(a, b)
    return function(v) return type(v) == "number" and v == math.floor(v) and v >= a and v <= b end
end

local function is_bool(v) return type(v) == "boolean" end
-- the order of the saved games: one of the named orders, or "tag:<name>" (the games with that tag first)
local function sort_key(v)
    if type(v) ~= "string" then return false end
    for _, k in ipairs({ "added", "analysed", "played", "copies", "player", "date", "name", "moves" }) do if v == k then return true end end
    return #v <= 40 and v:match("^tag:.+") ~= nil
end
-- seconds from 0 (off) to 5 in steps of half a second
local function half_seconds(v) return type(v) == "number" and v >= 0 and v <= 5 and v * 2 == math.floor(v * 2) end
local function short_string(v) return type(v) == "string" and #v <= 64 end
local function name_list(v)
    if type(v) ~= "table" then return false end
    for _, n in ipairs(v) do if type(n) ~= "string" or #n > 64 then return false end end
    return #v <= 200
end

Settings.SCHEMA = {
    ["play.size"]        = { default = 9,        check = enum(9, 13, 19) },
    ["play.engine"]      = { default = "gnugo",  check = enum("gnugo", "pachi", "remote") },
    ["play.level"]       = { default = 3,        check = int_between(1, 10) },
    ["play.human_color"] = { default = "B",      check = enum("B", "W", "random") },
    ["play.handicap"]    = { default = 0,        check = function(v) return v == 0 or int_between(2, 9)(v) end },
    ["play.rules"]       = { default = "Chinese", check = enum("Chinese", "Japanese") },
    ["view.coordinates"] = { default = true,     check = is_bool },
    ["view.move_numbers"] = { default = false,   check = is_bool },
    ["view.games_per_page"] = { default = 9,     check = int_between(3, 20) },
    ["dgs.user"]         = { default = "",       check = short_string },
    ["dgs.per_page"]     = { default = 6,        check = enum(1, 2, 4, 6, 9) },   -- games per page on the Elipsa's game grid
    ["ogs.per_page"]     = { default = 6,        check = enum(1, 2, 4, 6, 9) },   -- the same for the OGS page
    ["library.per_page"] = { default = 6,        check = enum(1, 2, 4, 6, 9, 12, 16, 20, 25, 30) },   -- the same for the saved games, up to 6 across and 5 down
    ["library.list_per_page"] = { default = 20,  check = int_between(8, 40) },    -- rows on a page of the saved games' list (Elipsa)
    ["library.sort"]     = { default = "added",  check = sort_key },   -- the order of the saved games (newest added first)
    ["ogs.user"]         = { default = "",       check = short_string },
    ["ogs.chat"]         = { default = true,     check = is_bool },
    ["view.ogs_refresh_every"] = { default = 10, check = int_between(0, 100) },
    ["view.ogs_button_pause"] = { default = 1, check = half_seconds },
    ["ogs.keep_awake"]   = { default = true,     check = is_bool },
    -- which set of screens to use: "auto" decides from the device (see goreader/app/device_profile.lua)
    ["device.layout"]    = { default = "auto",   check = enum("auto", "forma", "large") },
    -- optional parts of GOReader, off until turned on in Settings > Optional features
    ["features.dgs"]     = { default = false, check = is_bool },
    ["features.joseki"]  = { default = false, check = is_bool },
    ["books.corner_on"]  = { default = true,  check = is_bool },   -- the hot corner in a Go book (Elipsa): a small board that opens the menu
    ["books.corner"]     = { default = "top_right", check = enum("top_right", "top_left", "bottom_right", "bottom_left") },
    ["view.side_move"]   = { default = true,  check = is_bool },   -- a tap at the side of a board steps one move (saved games, Go book replays: Elipsa)
    ["books.open_in_goreader"] = { default = true, check = is_bool },   -- an interactive Go book opens in GOReader from anywhere in KOReader
    ["ogs.muted"]        = { default = {},       check = name_list },
    ["zen.hidden"]       = { default = {},       check = name_list },   -- home tiles left off GOReader's ZenOS widget, by name
    ["ogs.quick_replies"] = { default = QM.DEFAULTS, check = QM.valid_list },
    ["remote.url"]       = { default = "",       check = function(v) return type(v) == "string" and #v <= 200 and (v == "" or v:match("^https://")) ~= nil end },
}

local function copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for i, x in ipairs(v) do t[i] = x end
    return t
end

--[[ opts: storage (services/storage), file (default root/settings.json),
            secrets_file (default the hidden root/.goreader_secrets.json; the app passes a file in
            KOReader's settings folder), legacy_secrets_file (default root/secrets.json: moved away) ]]
function Settings.new(opts)
    local st = assert(opts.storage, "storage is required")
    local self = setmetatable({
        storage = st,
        file = opts.file or (st.root .. "/settings.json"),
        secrets_file = opts.secrets_file or (st.root .. "/.goreader_secrets.json"),
        legacy_secrets_file = opts.legacy_secrets_file or (st.root .. "/secrets.json"),
        values = {}, secrets = {}, warning = nil,
    }, Settings)
    for k, def in pairs(Settings.SCHEMA) do self.values[k] = copy(def.default) end
    return self
end

-- Load from disk. Always leaves usable values. Returns true, or false + why.
function Settings:load()
    self.warning = nil
    local text = self.storage:read(self.file)
    if text then
        local data = json.decode(text)
        if type(data) ~= "table" or data[1] ~= nil then
            self.storage.fs.rename(self.file, self.file .. ".bad")
            self.warning = "settings file was damaged; defaults restored"
        else
            for k, v in pairs(data) do
                local def = Settings.SCHEMA[k]
                if def and def.check(v) then self.values[k] = copy(v) end
            end
        end
    end
    local stext = self.storage:read(self.secrets_file)
    if stext then
        local s = json.decode(stext)
        if type(s) == "table" and s[1] == nil then self.secrets = s end
    end
    self:_move_legacy_secrets(stext ~= nil)
    return self.warning == nil, self.warning
end

--[[ An older version kept the sign-ins in secrets.json inside the GOReader folder, where KOReader lists
     it. Move what it holds to the hidden file (unless that already has them) and wipe the old one. ]]
function Settings:_move_legacy_secrets(have_new)
    local old = self.legacy_secrets_file
    if not old or old == self.secrets_file then return end
    local text = self.storage:read(old)
    if not text then return end
    if not have_new then
        local ok, s = pcall(json.decode, text)
        if ok and type(s) == "table" and s[1] == nil and next(s) then
            self.secrets = s
            if not self:_write_secrets() then return end          -- could not write the new copy: keep the old one
        end
    end
    -- overwrite, then remove (a plain delete leaves the text on the card)
    self.storage:write(old, string.rep(" ", #text))
    self.storage.fs.remove(old)
end

function Settings:_write_secrets()
    local ok, err = self.storage:ensure()
    if not ok then return nil, err end
    local wok, werr = self.storage:write(self.secrets_file, json.encode(self.secrets))
    if not wok then return nil, werr end
    -- owner-only where the filesystem supports it (the Kobo's FAT volume does not)
    os.execute("chmod 600 '" .. self.secrets_file:gsub("'", "'\\''") .. "' 2>/dev/null")
    return true
end

function Settings:get(key)
    assert(Settings.SCHEMA[key], "unknown setting: " .. tostring(key))
    return copy(self.values[key])
end

-- Returns true, or nil + reason
function Settings:set(key, value)
    local def = Settings.SCHEMA[key]
    if not def then return nil, "unknown setting" end
    if not def.check(value) then return nil, "invalid value for " .. key end
    self.values[key] = copy(value)
    return true
end

function Settings:reset(key)
    local def = Settings.SCHEMA[key]
    if def then self.values[key] = copy(def.default) end
end

function Settings:save()
    local ok, err = self.storage:ensure()
    if not ok then return nil, err end
    local wok, werr = self.storage:write(self.file, json.encode(self.values))
    if not wok then return nil, werr end
    return true
end

-- ---------------------------------------------------------------------------
-- Secrets (the saved sign-ins)
-- ---------------------------------------------------------------------------

function Settings:get_secret(name) return self.secrets[name] end

function Settings:set_secret(name, value)
    if type(name) ~= "string" or name == "" then return nil, "bad name" end
    if value ~= nil and type(value) ~= "string" then return nil, "bad value" end
    self.secrets[name] = value
    return self:_write_secrets()
end

-- Forget every saved sign-in (and wipe the file)
function Settings:forget_secrets()
    self.secrets = {}
    local text = self.storage:read(self.secrets_file)
    if text then self.storage:write(self.secrets_file, string.rep(" ", #text)) end
    self.storage.fs.remove(self.secrets_file)
end

return Settings

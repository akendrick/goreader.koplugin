--[[
    goreader/services/gametags.lua - the tags of the saved games (ai-review, commented game, pro game, and the reader's own).

    Kept beside the games in one small file, game_tags.json, by the game's file name, so that the games themselves are never
    changed and a download that rewrites a Dragon Go Server game keeps its tags. Each tag has a picture (ui/icons.lua, Icons.tag).

        local tags = Tags.new(storage)
        tags:toggle("dgs-amy-12.sgf", "pro")        tags:has(file, id)      tags:get(file) -> { id, ... }
        tags:add_custom("endgame")  -> id           tags:all() -> { { id, label, builtin }, ... }
--]]
local json = require("goreader.services.json")

local Tags = {}
Tags.__index = Tags

-- The tags that come with GOReader, in the order they are drawn on a game
Tags.BUILT_IN = {
    { id = "ai-review", label = "AI review" },
    { id = "commented", label = "Commented game" },
    { id = "pro", label = "Pro game" },
    { id = "dgs", label = "DGS" },          -- put on every Dragon Go Server game kept in Saved games, so they can be found together
}
-- The tags that come with the Go books
Tags.BOOK_BUILT_IN = {
    { id = "favourite", label = "Favourite" },
    { id = "to-read", label = "To read" },
    { id = "reference", label = "Reference" },
}
-- Not chosen by hand: shown on a game that has lines played out in it
Tags.PLAYED = { id = "played", label = "Played out" }

-- "no-ai-review" is not a tag to choose: it is kept on a game the engine has looked at when the reader switched its AI review mark off
Tags.NO_AI = "no-ai-review"
local RESERVED = { ["ai-review"] = true, commented = true, pro = true, dgs = true, played = true, copies = true, ["no-ai-review"] = true }

--[[ opts: file (default "game_tags.json": the Go books keep theirs in "book_tags.json"), built_in (the tags that come with it) ]]
function Tags.new(storage, opts)
    opts = opts or {}
    return setmetatable({ storage = storage, path = (storage.root or ".") .. "/" .. (opts.file or "game_tags.json"), data = nil,
                          built_in = opts.built_in or Tags.BUILT_IN }, Tags)
end

-- Read again when another copy of this object (the reader of Saved games, the Dragon Go Server pages) has written the file since
function Tags:_stamp() return self.storage.mtime and self.storage:mtime(self.path) or 0 end

function Tags:_load()
    if self.data and self.stamp == self:_stamp() then return self.data end
    self.stamp = self:_stamp()
    local text = self.storage.read and self.storage:read(self.path)
    local ok, t = pcall(json.decode, text or "")
    local data = (ok and type(t) == "table") and t or {}
    data.games = type(data.games) == "table" and data.games or {}
    data.custom = type(data.custom) == "table" and data.custom or {}
    self.data = data
    return data
end

function Tags:_save()
    if not self.storage.write then return nil, "no storage" end
    local ok, err = self.storage:write(self.path, json.encode(self.data))
    self.stamp = self:_stamp()
    return ok, err
end

function Tags:get(file)
    local out = {}
    for _, id in ipairs(self:_load().games[file] or {}) do out[#out + 1] = id end
    return out
end

function Tags:has(file, id)
    for _, t in ipairs(self:_load().games[file] or {}) do if t == id then return true end end
    return false
end

-- Turn a tag on or off for a game. Returns true, or nil and why it was not kept.
function Tags:set(file, id, on)
    local data = self:_load()
    local list, out = data.games[file] or {}, {}
    for _, t in ipairs(list) do if t ~= id then out[#out + 1] = t end end
    if on then out[#out + 1] = id end
    data.games[file] = #out > 0 and out or nil
    return self:_save()
end

function Tags:toggle(file, id) return self:set(file, id, not self:has(file, id)) end

-- A game was deleted or renamed: its tags go (or move) with it
function Tags:forget(file)
    local data = self:_load()
    if data.games[file] then data.games[file] = nil; self:_save() end
end

-- The reader's own tags
function Tags:custom()
    local out = {}
    for _, n in ipairs(self:_load().custom) do out[#out + 1] = n end
    return out
end

function Tags:add_custom(name)
    name = tostring(name or ""):gsub("%s+", " "):match("^%s*(.-)%s*$")
    if name == "" then return nil, "empty" end
    if #name > 24 then return nil, "too long" end
    local data = self:_load()
    local low = name:lower()
    if RESERVED[low] then return nil, "that tag is already there" end
    for _, b in ipairs(self.built_in) do if b.label:lower() == low then return b.id end end     -- a tag that comes with it, by its name: use it
    for _, b in ipairs(self.built_in) do if b.id == low then return nil, "that tag is already there" end end
    for _, n in ipairs(data.custom) do if n:lower() == low then return n end end         -- already there: use it
    data.custom[#data.custom + 1] = name
    self:_save()
    return name
end

-- Every tag that can be chosen: the built-in ones, then the reader's own
function Tags:all()
    local out = {}
    for _, b in ipairs(self.built_in) do out[#out + 1] = { id = b.id, label = b.label, builtin = true } end
    for _, n in ipairs(self:_load().custom) do out[#out + 1] = { id = n, label = n } end
    return out
end

function Tags:label(id)
    if id == Tags.PLAYED.id then return Tags.PLAYED.label end
    if id == "copies" then return "Copies" end
    for _, t in ipairs(self:all()) do if t.id == id then return t.label end end
    return id
end

return Tags

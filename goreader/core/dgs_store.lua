--[[
    goreader/core/dgs_store.lua - Dragon Go Server games kept in the Saved Games folder.

    A running game is downloaded once and saved as dgs-<opponent>-<id>.sgf. Next time
    the list of your games is fetched, each one is compared with what is on the reader
    by its DGS move id (it changes with every move): if it is the same the saved file is
    used and nothing is downloaded. A changed game is downloaded again, and any notes
    you wrote on moves of the old file are carried over into the new one.

    An index (dgs-index.json) remembers which move id each saved file is at. Files
    are plain SGF, so they also show up in Saved games.
--]]

local json    = require("goreader.services.json")
local SGF     = require("goreader.core.sgf")
local Lines   = require("goreader.core.sgflines")
local Storage = require("goreader.services.storage")

local Store = {}
Store.__index = Store

--[[ opts: storage (services/storage), index_path (default <root>/dgs-index.json), tags (services/gametags: every game kept here
     is given the "dgs" tag, once, when its file is first written) ]]
function Store.new(opts)
    local st = assert(opts.storage)
    return setmetatable({
        storage = st, index_path = opts.index_path or (st.root .. "/dgs-index.json"), index = nil, tags = opts.tags,
        games_path = opts.games_path or (st.root .. "/dgs-games.json"),
    }, Store)
end

-- The "dgs" tag for a game file that did not exist before (a tag taken off by hand is not put back by the next download)
function Store:_tag_new(opponent, gid, was_there)
    if self.tags and not was_there then pcall(function() self.tags:set(Store.file_name(opponent, gid), "dgs", true) end) end
end

--[[ The list of running games as DGS last said it, kept so that Your games can open without a connection: the games with the
     player names and whose move it is, and the user they were fetched for. ]]
function Store:save_games(games, user)
    if type(games) ~= "table" then return nil end
    local ok, text = pcall(json.encode, { user = user, games = games })
    if not ok then return nil, "cannot encode" end
    return self.storage:write(self.games_path, text)
end

function Store:load_games()
    local text = self.storage:read(self.games_path)
    local ok, t = pcall(json.decode, text or "")
    if ok and type(t) == "table" and type(t.games) == "table" and #t.games > 0 then return t.games, t.user end
end

-- Has a list of games ever been kept (even an empty one)? Not before the first time DGS is opened online here.
function Store:has_list()
    local text = self.storage:read(self.games_path)
    local ok, t = pcall(json.decode, text or "")
    return ok and type(t) == "table" and type(t.games) == "table"
end

--[[ Messages the reader has marked as read here. Kept on the reader as well as told to DGS, because DGS will not move one that
     is still waiting for a reply, and it must not come back as new. ]]
function Store:mail_read()
    local text = self.storage:read((self.games_path:gsub("dgs%-games%.json$", "dgs-mail-read.json")))
    local ok, t = pcall(json.decode, text or "")
    local set = {}
    if ok and type(t) == "table" then for _, id in ipairs(t) do set[tonumber(id) or id] = true end end
    return set
end

function Store:mark_mail_read(ids)
    local set = self:mail_read()
    for _, id in ipairs(ids) do set[tonumber(id) or id] = true end
    local list = {}
    for id in pairs(set) do list[#list + 1] = id end
    table.sort(list, function(a, b) return tostring(a) > tostring(b) end)
    while #list > 300 do list[#list] = nil end                     -- only the recent ones matter
    local ok, text = pcall(json.encode, list)
    if ok then return self.storage:write((self.games_path:gsub("dgs%-games%.json$", "dgs-mail-read.json")), text) end
end

--[[ Games saved before the tag existed: give each dgs-*.sgf the "dgs" tag, once (remembered in the index). Returns how many. ]]
function Store:tag_existing()
    if not self.tags then return 0 end
    local idx = self:_load()
    if idx.__dgs_tagged then return 0 end
    local n = 0
    for _, f in ipairs(self.storage:list_games() or {}) do
        if f.name:match("^dgs%-") and not self.tags:has(f.name, "dgs") then self.tags:set(f.name, "dgs", true); n = n + 1 end
    end
    idx.__dgs_tagged = true
    self:_save()
    return n
end

-- The file name used for a game; the same one the replay screen saves your notes to
function Store.file_name(opponent, gid)
    return "dgs-" .. Storage.sanitize(opponent or "opponent", "opponent") .. "-" .. tostring(gid) .. ".sgf"
end

function Store:path(opponent, gid) return self.storage.dirs.games .. "/" .. Store.file_name(opponent, gid) end

function Store:_load()
    if self.index then return self.index end
    local text = self.storage:read(self.index_path)
    local ok, t = pcall(json.decode, text or "")
    self.index = (ok and type(t) == "table") and t or {}
    return self.index
end

function Store:_save()
    self.storage:write(self.index_path, json.encode(self.index or {}))
end

local function looks_like_sgf(text) return type(text) == "string" and text:match("^%s*%(%s*;") ~= nil end

-- The file as it is, tried lines and all, or nil
function Store:_raw(opponent, gid)
    local text = self.storage:read(self:path(opponent, gid))
    if looks_like_sgf(text) then return text end
end

-- The saved game whatever its move, without the tried lines (they are not part of the game), or nil
function Store:read_local(opponent, gid)
    local text = self:_raw(opponent, gid)
    return text and Lines.strip(text) or nil
end

--[[ Write a game's file without losing the lines already in it. `skip`: see core/sgflines.lua keep(). ]]
function Store:write_keeping_lines(opponent, gid, text, skip)
    if not looks_like_sgf(text) then return nil, "not_sgf" end
    local ok, err = self.storage:ensure()
    if not ok then return nil, err end
    local old = self:_raw(opponent, gid)
    local path = self:path(opponent, gid)
    local wok, werr = self.storage:write(path, old and Lines.keep(text, old, skip) or text)
    if not wok then return nil, werr end
    self:_tag_new(opponent, gid, old ~= nil)
    return path
end

-- The lines saved for the position at the end of `path` (nodes from the root): see Lines.branches
function Store:lines(opponent, gid, path)
    return Lines.branches(self:_raw(opponent, gid), path)
end

--[[ The saved game if it is at this move id, else nil. Returns text, path. ]]
function Store:lookup(gid, move_id, opponent)
    local e = self:_load()[tostring(gid)]
    if not e or move_id == nil or tostring(e.move_id) ~= tostring(move_id) then return nil end
    local text = self:read_local(opponent, gid)
    if not text then return nil end
    return text, self:path(opponent, gid)
end

-- Notes (move comments) you wrote in `old` are put into `new` where the same move is at the same place
function Store.merge_notes(old_text, new_text)
    local ok, merged = pcall(function()
        local og, ng = SGF.parse(old_text), SGF.parse(new_text)
        if not og or not ng then return new_text end
        local function line(game)
            local out, n = {}, game.root
            while n do out[#out + 1] = n; n = n.children[1] end
            return out
        end
        local a, b = line(og), line(ng)
        local changed = false
        for i = 2, math.min(#a, #b) do
            local o, n = a[i], b[i]
            local same = (o.props.B and n.props.B and o.props.B[1] == n.props.B[1])
                      or (o.props.W and n.props.W and o.props.W[1] == n.props.W[1])
            if same and o.props.C and o.props.C[1] ~= "" and (not n.props.C or n.props.C[1] ~= o.props.C[1]) then
                n.props.C = { o.props.C[1] }
                changed = true
            end
        end
        if not changed then return new_text end
        return SGF.write(ng)
    end)
    if ok and type(merged) == "string" then return merged end
    return new_text
end

--[[ Save a downloaded game and remember its move id. Notes from an earlier saved copy are kept.
     Returns the text as saved, path | nil, reason. ]]
function Store:record(gid, move_id, opponent, text)
    if not looks_like_sgf(text) then return nil, "not_sgf" end
    local path = self:path(opponent, gid)
    local old = self:_raw(opponent, gid)
    local out = text
    if old then out = Lines.keep(Store.merge_notes(Lines.strip(old), text), old) end
    local ok, err = self.storage:write(path, out)
    if not ok then return nil, err end
    self:_load()[tostring(gid)] = { move_id = tostring(move_id), file = Store.file_name(opponent, gid) }
    self:_save()
    self:_tag_new(opponent, gid, old ~= nil)
    return Lines.strip(out), path
end

return Store

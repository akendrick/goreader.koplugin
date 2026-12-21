--[[
    goreader/services/library.lua - the list of saved games.

    Reads just enough of each SGF to show a row (players, result, date, size,
    number of moves), sorts, filters and pages the list. Titles shown on the
    reader drop non-Latin characters (the e-ink fonts lack them); the full
    text is kept for searching.

        local lib = Library.new{ storage = st }
        lib:scan()
        local page = lib:page(1, 9, { sort = "recent", filter = "ann" })
--]]

local Dupes = require("goreader.core.dupes")

local Library = {}
Library.__index = Library

-- ASCII-only display text
function Library.latin_only(s)
    s = tostring(s or ""):gsub("[\128-\255]", ""):gsub("%(%s*%)", ""):gsub("%s+", " ")     -- "Shin Jinseo (<Korean>)" is not left as "Shin Jinseo ()"
    return s:match("^%s*(.-)%s*$")
end

-- Value of the first NAME[...] property (handles \] escapes), or nil.
-- Lua patterns have no alternation, so the value is scanned by hand.
local function prop(head, name)
    local from = 1
    while true do
        local s, e = head:find(name .. "[", from, true)
        if not s then return nil end
        local before = s > 1 and head:sub(s - 1, s - 1) or ";"
        if not before:match("%u") then               -- not the tail of a longer name
            local buf, i = {}, e + 1
            while i <= #head do
                local c = head:sub(i, i)
                if c == "\\" then buf[#buf + 1] = head:sub(i + 1, i + 1); i = i + 2
                elseif c == "]" then return table.concat(buf)
                else buf[#buf + 1] = c; i = i + 1 end
            end
            return table.concat(buf)
        end
        from = e + 1
    end
end

-- Read the header fields of an SGF text
function Library.read_header(text)
    local head = text:sub(1, 4096)
    local moves = 0
    for _ in require("goreader.core.sgflines").strip(text):gmatch(";[BW]%[") do moves = moves + 1 end
    local size = tonumber((prop(head, "SZ") or "19"):match("^%d+")) or 19
    return {
        black = prop(head, "PB") or "", white = prop(head, "PW") or "",
        black_rank = prop(head, "BR") or "", white_rank = prop(head, "WR") or "",
        result = prop(head, "RE") or "", date = prop(head, "DT") or "",
        name = prop(head, "GN") or "", event = prop(head, "EV") or "",
        komi = prop(head, "KM") or "", handicap = prop(head, "HA") or "", rules = prop(head, "RU") or "",
        source = prop(head, "SO") or "", time = prop(head, "TM") or "",
        size = size, moves = moves,
    }
end

function Library.new(opts)
    return setmetatable({ storage = assert(opts.storage), tags = opts.tags, entries = {}, errors = {} }, Library)
end

local function title_for(h, file_name)
    local b, w = Library.latin_only(h.black), Library.latin_only(h.white)
    if b ~= "" and w ~= "" then return b .. " vs " .. w end
    local n = Library.latin_only(h.name)
    if n ~= "" then return n end
    return (file_name:gsub("%.[sS][gG][fF]$", ""))
end

--[[ Read every game's header. Returns the number of games. Unreadable files
     are listed in self.errors, not fatal. ]]
function Library:scan(opts)
    self.entries, self.errors = {}, {}
    local hide = opts and opts.hide                       -- hide(file_name) -> true: this game is not listed (it is shown elsewhere)
    for _, f in ipairs(self.storage:list_games()) do
        local text, err
        if not (hide and hide(f.name)) then text, err = self.storage:read(f.path) end
        if hide and hide(f.name) then
            -- not listed
        elseif not text then
            self.errors[#self.errors + 1] = f.name .. ": " .. tostring(err)
        elseif not text:match("^%s*%(%s*;") then
            self.errors[#self.errors + 1] = f.name .. ": not an SGF file"
        else
            local h = Library.read_header(text)
            h.path, h.file = f.path, f.name
            h.added = self.storage.mtime and self.storage:mtime(f.path) or 0       -- when it arrived (or was last saved)
            h.title = title_for(h, f.name)
            h.finished = h.result ~= ""
            -- engine notes (see core/analysis.lua), ours or AI Sensei's
            h.analysed = text:find("GA[wr=", 1, true) ~= nil or text:find("AP[ai-sensei", 1, true) ~= nil
            h.lines = require("goreader.core.sgflines").has(text)                       -- lines played out in it (Try moves)
            local _, n = text:gsub("GRL%[", "")
            h.line_count = n
            local _, cn = text:gsub("[;%]%s]C%[", "")
            h.comments = cn                                                           -- moves with a comment (to tell copies apart)
            h.key, h.nmoves = Dupes.moves_key(require("goreader.core.sgflines").strip(text))
            h.tags = self.tags and self.tags:get(f.name) or {}
            h.marks = Library.marks(h, self.tags)
            h.search = (h.black .. " " .. h.white .. " " .. h.name .. " " .. h.event .. " " .. f.name):lower()
            self.entries[#self.entries + 1] = h
        end
    end
    -- copies of the same game: each carries how many there are and which group it is in, then the marks are made
    self.copy_groups = Dupes.groups(self.entries)
    for gi, g in ipairs(self.copy_groups) do
        for _, e in ipairs(g) do e.copies, e.group = #g, gi end
    end
    for _, e in ipairs(self.entries) do e.marks = Library.marks(e, self.tags) end
    return #self.entries
end

-- The pictures a game carries, in the order they are drawn: the engine's, lines played out, then the tags
function Library.marks(e, tags)
    local has, out = {}, {}
    for _, id in ipairs(e.tags or {}) do has[id] = true end
    if (e.analysed and not has["no-ai-review"]) or has["ai-review"] then out[#out + 1] = "ai-review" end        -- the reader can switch it off
    if e.lines then out[#out + 1] = "played" end
    if e.copies then out[#out + 1] = "copies" end
    local order = tags and tags:all() or require("goreader.services.gametags").BUILT_IN
    for _, t in ipairs(order) do
        if t.id ~= "ai-review" and has[t.id] then out[#out + 1] = t.id end
    end
    return out
end

function Library.has_mark(e, id)
    for _, m in ipairs(e.marks or {}) do if m == id then return true end end
    return false
end

-- The name of the other player: the one who is not the reader (names in `me`), else Black
function Library.opponent(e, me)
    local function is_me(n) for _, m in ipairs(me or {}) do if m ~= "" and m:lower() == n:lower() then return true end end return false end
    local b, w = e.black, e.white
    if b ~= "" and w ~= "" then
        if is_me(b) and not is_me(w) then return w end
        if is_me(w) and not is_me(b) then return b end
    end
    return b ~= "" and b or w
end

local SORTS = {
    name   = function(a, b) return a.title:lower() < b.title:lower() end,
    date   = function(a, b) if a.date ~= b.date then return a.date > b.date end return a.file < b.file end,
    added  = function(a, b) if a.added ~= b.added then return a.added > b.added end return a.file > b.file end,
    recent = function(a, b) if a.date ~= b.date then return a.date > b.date end return a.file > b.file end,
    moves  = function(a, b) if a.moves ~= b.moves then return a.moves > b.moves end return a.file < b.file end,
    -- games with lines played out in them first, the newest of them first
    played = function(a, b)
        if (a.lines or false) ~= (b.lines or false) then return a.lines == true end
        if a.added ~= b.added then return a.added > b.added end
        return a.file > b.file
    end,
    -- the games the engine has looked at first, the newest of them first, then the others in the same way
    analysed = function(a, b)
        if (a.analysed or false) ~= (b.analysed or false) then return a.analysed == true end
        if a.added ~= b.added then return a.added > b.added end
        return a.file > b.file
    end,
}

--[[ opts: sort ("added" newest first | "analysed" | "played" | "player" | "tag:<id>" (that tag's games first) | "name" | "date" |
                  "recent" | "moves"),
          filter (text, matches players, game name, event and file name), unfinished (only games without a result),
          only (a mark id, or a list of them: only the games that have any of them), me (the reader's own player names, for "player") ]]
function Library:page(page, per_page, opts)
    opts = opts or {}
    per_page = math.max(1, per_page or 9)
    local list = {}
    local needle = opts.filter and opts.filter:lower():match("^%s*(.-)%s*$") or ""
    local only = type(opts.only) == "string" and { opts.only } or opts.only
    local function wanted(e)                                  -- no marks chosen: every game; else the games with any of them
        if not only or #only == 0 then return true end
        for _, id in ipairs(only) do if Library.has_mark(e, id) then return true end end
        return false
    end
    for _, e in ipairs(self.entries) do
        if (needle == "" or e.search:find(needle, 1, true)) and not (opts.unfinished and e.finished) and wanted(e) then
            list[#list + 1] = e
        end
    end
    local sort = opts.sort or "recent"
    local order = SORTS[sort]
    local tag = sort:match("^tag:(.+)$")
    if tag then
        order = function(a, b)
            local x, y = Library.has_mark(a, tag), Library.has_mark(b, tag)
            if x ~= y then return x end
            if a.added ~= b.added then return a.added > b.added end
            return a.file > b.file
        end
    elseif sort == "copies" then
        order = function(a, b)
            if (a.group or math.huge) ~= (b.group or math.huge) then return (a.group or math.huge) < (b.group or math.huge) end
            if a.group then
                if (a.nmoves or 0) ~= (b.nmoves or 0) then return (a.nmoves or 0) > (b.nmoves or 0) end
                return a.file < b.file
            end
            if a.added ~= b.added then return a.added > b.added end
            return a.file > b.file
        end
    elseif sort == "player" then
        order = function(a, b)
            local x, y = Library.opponent(a, opts.me):lower(), Library.opponent(b, opts.me):lower()
            if x ~= y then return x < y end
            if a.added ~= b.added then return a.added > b.added end
            return a.file > b.file
        end
    end
    table.sort(list, order or SORTS.recent)
    local pages = math.max(1, math.ceil(#list / per_page))
    page = math.max(1, math.min(page or 1, pages))
    local items = {}
    for i = (page - 1) * per_page + 1, math.min(#list, page * per_page) do items[#items + 1] = list[i] end
    return { items = items, page = page, pages = pages, total = #list }
end

-- The orders offered to the reader, in the order of the menu: { key, label }
Library.SORT_CHOICES = {
    { "added", "Recently added" },
    { "player", "Player (A to Z)" },
    { "analysed", "AI review first" },
    { "played", "Played out first" },
    { "copies", "Same game together" },
    { "date", "Game date" },
    { "name", "Name (A to Z)" },
    { "moves", "Most moves" },
}

-- Everything about a game, as lines for the long-press pop-up
function Library.details(e, tags)
    local function who(name, rank)
        name = Library.latin_only(name)
        if name == "" then name = "?" end
        return rank ~= "" and (name .. "  (" .. Library.latin_only(rank) .. ")") or name
    end
    local out = {
        "Black:  " .. who(e.black or "", e.black_rank or ""),
        "White:  " .. who(e.white or "", e.white_rank or ""),
    }
    local function add(label, v) if v and v ~= "" then out[#out + 1] = label .. ":  " .. Library.latin_only(v) end end
    add("Result", (e.result or "") ~= "" and e.result or "unfinished")
    add("Date", e.date); add("Game", e.name); add("Event", e.event)
    local komi, handicap = e.komi or "", e.handicap or ""
    out[#out + 1] = "Board:  " .. (e.size or 19) .. "x" .. (e.size or 19) .. (komi ~= "" and ("   Komi: " .. komi) or "")
        .. ((handicap ~= "" and handicap ~= "0") and ("   Handicap: " .. handicap) or "")
    add("Rules", e.rules); add("Time", e.time); add("From", e.source)
    out[#out + 1] = "Moves:  " .. (e.moves or 0)
    local marks = {}
    for _, id in ipairs(e.marks or {}) do
        marks[#marks + 1] = tags and tags:label(id) or id
    end
    out[#out + 1] = "Marks:  " .. (#marks > 0 and table.concat(marks, ", ") or "none")
    if e.lines then out[#out + 1] = "Played out:  " .. e.line_count .. (e.line_count == 1 and " line" or " lines") end
    if e.copies then out[#out + 1] = "Copies:  " .. e.copies .. " of this game are saved" end
    out[#out + 1] = "File:  " .. (e.file or "")
    return out
end

-- One-line description for a row: "19x19  W+R  2026-10-03  187 moves"
function Library.describe(e)
    local parts = { e.size .. "x" .. e.size }
    if e.result ~= "" then parts[#parts + 1] = Library.latin_only(e.result) end
    if e.date ~= "" then parts[#parts + 1] = Library.latin_only(e.date) end
    parts[#parts + 1] = e.moves .. (e.moves == 1 and " move" or " moves")
    return table.concat(parts, "  ")
end

return Library

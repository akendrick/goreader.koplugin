--[[
    goreader/core/notebook.lua - the Go Notes Book: one notebook for all Go books.

    Plain files, so they are easy to copy and to export later:
        <dir>/index.json          what the list shows, small and quick to read
        <dir>/entry-<id>.json     one note: book, place, quote, context, a copy of the diagram, typed text,
                                  pen strokes and topics
    Pen strokes are points in fractions of the writing area, so they redraw at any size.

    See docs/elipsa-2e/GO_NOTES_BOOK.md. No drawing and no KOReader here.
--]]

local json = require("goreader.services.json")

local Notebook = {}
Notebook.__index = Notebook

Notebook.VERSION = 1
Notebook.TOPICS = { "opening", "joseki", "middle game", "life and death", "tesuji", "endgame" }

local function read(p) local f = io.open(p, "rb"); if not f then return nil end local t = f:read("*a"); f:close(); return t end

-- Never leaves half a file: the old one stays until the new one is complete
local function write(p, text)
    local f, err = io.open(p .. ".part", "wb")
    if not f then return nil, err end
    local ok, werr = f:write(text)
    local closed, cerr = f:close()
    if not ok or not closed then os.remove(p .. ".part"); return nil, werr or cerr end
    return os.rename(p .. ".part", p)
end

--[[ opts: dir, mkdir(path), now() -> "YYYY-MM-DD HH:MM" ]]
function Notebook.new(opts)
    return setmetatable({
        dir = assert(opts.dir), mkdir = opts.mkdir or function() end,
        now = opts.now or function() return os.date("%Y-%m-%d %H:%M") end,
    }, Notebook)
end

function Notebook:_index()
    local text = read(self.dir .. "/index.json")
    if not text then return { v = Notebook.VERSION, next = 1, entries = {} } end
    local ok, idx = pcall(json.decode, text)
    -- an unreadable index is an error, not an empty notebook: writing over it would lose the list
    assert(ok and type(idx) == "table" and type(idx.entries) == "table", "the notes index is unreadable")
    return idx
end

function Notebook:_path(id) return self.dir .. "/entry-" .. tostring(id) .. ".json" end

-- A note not yet saved
function Notebook:entry(fields)
    local e = { v = Notebook.VERSION, created = self.now(), book = {}, topics = {}, strokes = {}, text = "" }
    for k, v in pairs(fields or {}) do e[k] = v end
    return e
end

-- Nothing the reader wrote or captured: it can be thrown away without asking
function Notebook.is_empty(e)
    return (e.text or "") == "" and (e.quote or "") == "" and not e.diagram and #(e.strokes or {}) == 0
end

-- The first words that say what the note is about
function Notebook.preview(e)
    local s = (e.text and e.text ~= "" and e.text) or (e.quote and e.quote ~= "" and e.quote)
        or (e.diagram and (e.diagram.caption ~= "" and e.diagram.caption or "Diagram"))
        or (#(e.strokes or {}) > 0 and "Handwriting") or "Empty note"
    s = s:gsub("%s+", " ")
    if #s > 70 then s = s:sub(1, 67):gsub("[\128-\255]+$", "") .. "..." end
    return s
end

function Notebook:save(e)
    self.mkdir(self.dir)
    local idx = self:_index()
    if not e.id then e.id = idx.next; idx.next = idx.next + 1 end
    e.changed = self.now()
    local ok, err = write(self:_path(e.id), json.encode(e))
    if not ok then return nil, err end
    local row = { id = e.id, book = e.book and e.book.title or "", chapter = e.chapter or "", preview = Notebook.preview(e),
                  created = e.created, changed = e.changed, topics = e.topics or {},
                  ink = #(e.strokes or {}) > 0, diagram = e.diagram ~= nil }
    local at
    for i, r in ipairs(idx.entries) do if r.id == e.id then at = i end end
    idx.entries[at or (#idx.entries + 1)] = row
    ok, err = write(self.dir .. "/index.json", json.encode(idx))
    if not ok then return nil, err end
    return e.id
end

function Notebook:load(id)
    local text = read(self:_path(id))
    if not text then return nil, "missing" end
    local ok, e = pcall(json.decode, text)
    if not ok or type(e) ~= "table" then return nil, "unreadable" end
    e.book, e.topics, e.strokes = e.book or {}, e.topics or {}, e.strokes or {}
    return e
end

function Notebook:delete(id)
    local idx = self:_index()
    for i = #idx.entries, 1, -1 do if idx.entries[i].id == id then table.remove(idx.entries, i) end end
    local ok, err = write(self.dir .. "/index.json", json.encode(idx))
    if not ok then return nil, err end
    os.remove(self:_path(id))
    return true
end

function Notebook:list() return self:_index().entries end

--[[ Rows grouped for the list: mode "book" | "date" | "topic".
     rows: anything with book, chapter, changed, topics. Returns { { header, rows } }. ]]
function Notebook.grouped(rows, mode)
    local groups, byname = {}, {}
    local function put(name, row)
        if not byname[name] then byname[name] = { header = name, rows = {} }; groups[#groups + 1] = byname[name] end
        table.insert(byname[name].rows, row)
    end
    for _, r in ipairs(rows) do
        if mode == "topic" then
            if #(r.topics or {}) == 0 then put("(no topic)", r) end
            for _, t in ipairs(r.topics or {}) do put(t, r) end
        elseif mode == "date" then put((r.changed or ""):sub(1, 10) ~= "" and r.changed:sub(1, 10) or "(no date)", r)
        else put((r.book or "") ~= "" and r.book or "(no book)", r) end
    end
    table.sort(groups, function(a, b)
        if mode == "date" then return a.header > b.header end
        return a.header:lower() < b.header:lower()
    end)
    for _, g in ipairs(groups) do
        table.sort(g.rows, function(a, b)
            if mode == "book" and (a.chapter or "") ~= (b.chapter or "") then return (a.chapter or "") < (b.chapter or "") end
            return (a.changed or "") > (b.changed or "")
        end)
    end
    return groups
end

return Notebook

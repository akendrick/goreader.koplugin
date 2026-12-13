--[[
    goreader/app/notes_app.lua - "Go Notes": every note from every Go book in one list, with what you highlighted
    or pencilled in those books; opening a note; making one from a highlight or a diagram.
--]]

local UIManager  = require("ui/uimanager")
local Env        = require("goreader.app.env")
local Notebook   = require("goreader.core.notebook")
local Highlights = require("goreader.book.highlights")
local NoteView   = require("goreader.ui.noteview")

local App = {}
App.__index = App

local MODES = { "book", "date", "topic" }
local loadfile, setfenv = rawget(_G, "loadfile"), rawget(_G, "setfenv")

--[[ opts: home, books() -> the Go books list, open_book(path, position) ]]
function App.new(opts)
    return setmetatable({ home = opts.home, books = opts.books, open_book = opts.open_book, mode = "book" }, App)
end

function App:notebook()
    if not self._notebook then
        local lfs = require("libs/libkoreader-lfs")
        self._notebook = Notebook.new{ dir = Env.ROOT .. "/notes", mkdir = function(p) lfs.mkdir(Env.ROOT); lfs.mkdir(p) end }
    end
    return self._notebook
end

-- What KOReader and Pencil keep beside a book
local function read_book(path)
    local out = {}
    local ok, DocSettings = pcall(require, "docsettings")
    if ok and DocSettings:hasSidecarFile(path) then
        local got, list = pcall(function() return DocSettings:open(path):readSetting("annotations") end)
        if got then out.annotations = list end
    end
    local strokes = path:gsub("%.[eE][pP][uU][bB]$", ".sdr") .. "/pencil_strokes.lua"
    local chunk = loadfile(strokes)
    if chunk then
        if setfenv then setfenv(chunk, {}) end                  -- a data file: it gets nothing to call
        local got, data = pcall(chunk)
        if got and type(data) == "table" then out.strokes = data.strokes end
    end
    return out
end

-- ---------------------------------------------------------------------------
-- One note
-- ---------------------------------------------------------------------------

function App:edit_topics(entry, done)
    local has = {}
    for _, t in ipairs(entry.topics) do has[t] = true end
    local choices, names = {}, {}
    for _, t in ipairs(Notebook.TOPICS) do names[#names + 1] = t end
    for _, t in ipairs(entry.topics) do
        local known = false
        for _, s in ipairs(Notebook.TOPICS) do known = known or s == t end
        if not known then names[#names + 1] = t end
    end
    for _, t in ipairs(names) do choices[#choices + 1] = { t, (has[t] and "\226\156\147 " or "") .. t } end
    choices[#choices + 1] = { "+", "Another topic..." }
    Env.choice_dialog("Topics of this note", choices, function(choice)
        if choice == "+" then
            Env.text_dialog("New topic", "", "Add", function(text)
                text = text and text:gsub("^%s+", ""):gsub("%s+$", "")
                if text and text ~= "" and not has[text] then entry.topics[#entry.topics + 1] = text end
                done()
            end, false)
            return
        end
        if has[choice] then
            for i = #entry.topics, 1, -1 do if entry.topics[i] == choice then table.remove(entry.topics, i) end end
        else entry.topics[#entry.topics + 1] = choice end
        done()
    end)
end

function App:show_entry(entry, opts)
    opts = opts or {}
    local view = NoteView:new{
        entry = entry, notebook = self:notebook(), fresh = opts.fresh,
        on_close = opts.on_close,
        on_open_book = function(e) self.open_book(e.book.path, e.position) end,
        edit_text = function(initial, cb) Env.text_dialog("Note", initial, "Save", cb, true) end,
        edit_topics = function(e, done) self:edit_topics(e, done) end,
    }
    view.confirm_delete = function(go)
        local ConfirmBox = require("ui/widget/confirmbox")
        UIManager:show(ConfirmBox:new{ text = "Delete this note? It cannot be brought back.", ok_text = "Delete", ok_callback = go })
    end
    UIManager:show(view)
    UIManager:setDirty(nil, "full")
    return view
end

--[[ A note made inside a book. fields: book {title, path}, chapter, position, quote, context, diagram. It is
     saved at once when it has something in it, so Back never loses it; "Dismiss" throws it away. ]]
function App:capture(fields)
    local nb = self:notebook()
    local entry = nb:entry(fields)
    if not Notebook.is_empty(entry) then
        local ok, err = nb:save(entry)
        if not ok then Env.info("Could not save the note: " .. tostring(err)); return end
    end
    return self:show_entry(entry, { fresh = true })
end

-- ---------------------------------------------------------------------------
-- The list
-- ---------------------------------------------------------------------------

-- Rows of the list, in order: { text, mandatory, action }
function App.rows(notes, marks, mode)
    local all = {}
    for _, n in ipairs(notes) do all[#all + 1] = n end
    for _, m in ipairs(marks) do all[#all + 1] = m end
    local out = {
        { text = "+ New note", mandatory = "", action = { "new" } },
        { text = "Grouped by " .. mode .. "  (tap to change)", mandatory = "", action = { "mode" } },
    }
    for _, g in ipairs(Notebook.grouped(all, mode)) do
        out[#out + 1] = { text = "\226\150\160 " .. g.header, mandatory = "", bold = true }
        for _, r in ipairs(g.rows) do
            if r.id then
                local flags = (r.ink and "pen " or "") .. (r.diagram and "diagram " or "")
                out[#out + 1] = { text = "    " .. r.preview, mandatory = flags .. (r.changed or ""):sub(6, 10), action = { "note", r.id } }
            else
                out[#out + 1] = { text = "    " .. Highlights.preview(r), mandatory = "in book", action = { "mark", r } }
            end
        end
    end
    return out
end

function App:open(up)
    up = up or function() self.home() end
    self.up = up
    local ok, notes = pcall(function() return self:notebook():list() end)
    if not ok then Env.info("The notes could not be read:\n" .. tostring(notes)); return up() end
    local got, marks = pcall(Highlights.collect, self.books() or {}, read_book)
    if not got then marks = {} end
    local Menu = require("ui/widget/menu")
    local menu
    local function again() self:open(up) end
    menu = Menu:new{
        title = "Go Notes", item_table = App.rows(notes, marks, self.mode),
        covers_fullscreen = true, is_borderless = true, is_popout = false, title_multilines = false,
        onMenuSelect = function(_, item)
            local a = item.action
            if not a then return end
            UIManager:close(menu)
            if a[1] == "mode" then
                for i, m in ipairs(MODES) do if m == self.mode then self.mode = MODES[i % #MODES + 1]; break end end
                again()
            elseif a[1] == "new" then
                self:show_entry(self:notebook():entry{}, { fresh = true, on_close = again })
            elseif a[1] == "note" then
                local entry, why = self:notebook():load(a[2])
                if not entry then Env.info("This note could not be read (" .. tostring(why) .. ")."); return again() end
                self:show_entry(entry, { on_close = again })
            else
                self:open_mark(a[2], again)
            end
        end,
        close_callback = function() UIManager:close(menu); up() end,
    }
    UIManager:show(menu)
end

-- Something marked in a book: go there, or keep it as a note
function App:open_mark(m, back)
    if m.pencil then return self.open_book(m.path, m.page) end
    Env.choice_dialog(Highlights.preview(m), {
        { "book", "Open the book there" }, { "note", "Make a Go Note from it" }, { "back", "Back to the list" },
    }, function(choice)
        if choice == "book" then self.open_book(m.path, m.page)
        elseif choice == "note" then
            local entry = self:notebook():entry{ book = { title = m.book, path = m.path }, chapter = m.chapter,
                position = m.page, quote = m.quote, text = m.text }
            self:notebook():save(entry)
            self:show_entry(entry, { on_close = back })
        else back() end
    end)
end

return App

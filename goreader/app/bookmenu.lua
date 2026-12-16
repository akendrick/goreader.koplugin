--[[
    goreader/app/bookmenu.lua - press and hold on a Go book (the Elipsa): its cover, everything about it, its tags, what can be done.

        BookMenu.open(ctx, group, reopen, leave)

    group = { book, copies } as Booklist.group makes it; `reopen` shows the page of books again (it is called when the window is
    left); `leave` takes the page away when a book is opened. The window is ui/gamedetails.lua: the cover upright on the left, the lines at the right (title, author, publisher,
    language, date, ISBN, the number of interactive diagrams, format, size, whether it is prepared, copies, file, folder, date,
    description), boxes for the tags (a picture and a name; inverted when chosen) and Open, Edit, Delete, Close. Edit is a second window.

    ctx = { tags (services/gametags with the book tags), meta (services/bookmeta), cover(book, w, h) -> Blitbuffer | nil,
            read_info(book) -> bookinfo table | nil, attributes(path) -> { size, modification } | nil, remove(path) -> true | nil, why,
            open(book), env = { info, text_dialog, choice_dialog, with_progress } }
--]]
local UIManager = require("ui/uimanager")
local Booklist  = require("goreader.book.booklist")

local BookMenu = {}

function BookMenu.file_of(book) return (book.source or book.path or ""):match("([^/]+)$") or book.title or "" end
function BookMenu.key(book) return Booklist.key(BookMenu.file_of(book)) end

-- The title and author to show: what the reader gave the book, else what the file says (the author only when `info` has it)
function BookMenu.shown(ctx, book, info)
    local m = ctx.meta:get(BookMenu.key(book)) or {}
    local title = (m.title or book.title or BookMenu.file_of(book)):gsub("%.kepub$", "")
    return title, m.author or (info and info.author) or nil, m
end

-- The tags a book carries, in the order of the list (the pictures on its cover)
function BookMenu.marks(ctx, book)
    local key, out = BookMenu.key(book), {}
    for _, t in ipairs(ctx.tags:all()) do if ctx.tags:has(key, t.id) then out[#out + 1] = t.id end end
    return out
end

local function commas(n)
    local s = tostring(math.floor(n))
    while true do
        local t, k = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
        s = t
        if k == 0 then break end
    end
    return s
end

local function where(c) return c.prepared and c.path or (c.source or c.path) end

-- The lines of the window
function BookMenu.lines(ctx, group, info)
    local book = group.book
    local _, author, m = BookMenu.shown(ctx, book, info)
    local out = {}
    local function add(label, v) if v and v ~= "" then out[#out + 1] = label .. ":  " .. v end end
    -- the title is the heading of the window; say when the reader's title or author is shown instead of the file's
    add("Author", (author or "not given") .. (m.author and "  (as you wrote it)" or ""))
    if m.title then add("Title in the file", book.title and book.title:gsub("%.kepub$", "") or BookMenu.file_of(book)) end
    add("Publisher", info and info.publisher); add("Language", info and info.language)
    add("Date", info and info.date); add("ISBN / ID", info and info.identifier)
    out[#out + 1] = "Diagrams:  " .. ((info and info.diagrams) and tostring(info.diagrams) or "not counted")
    local file = BookMenu.file_of(book)
    out[#out + 1] = "Format:  " .. (file:lower():find("%.kepub%.epub$") and "KEPUB (an EPUB)" or "EPUB")
    local a = ctx.attributes and ctx.attributes(where(book))
    local size = book.size or (a and a.size)
    if size then out[#out + 1] = "Size:  " .. Booklist.size_text(size) .. "  (" .. commas(size) .. " bytes)" end
    out[#out + 1] = "Prepared:  " .. (book.prepared and "yes (GOReader's copy)" or "not yet (on first open)")
    if #group.copies > 1 then out[#out + 1] = "Copies:  " .. #group.copies .. " of this book are saved" end
    add("File", file)
    add("Folder", (where(book) or ""):match("^(.*)/[^/]*$"))
    if a and a.modification then add("Changed", os.date("%Y-%m-%d", a.modification)) end
    add("About", info and info.description)
    return out
end

-- What was read from a book, kept for the session (reading takes a moment: the whole book is looked through for its diagrams)
local read_cache = {}

--[[ Open the window. Reading the book comes first, behind a "Reading the book..." message that runs its work a moment later, so the
     window is made and shown inside that work, never before it. ]]
function BookMenu.open(ctx, group, reopen, leave)
    local env = ctx.env
    local book = group.book
    local function show()
        local cache_key = where(book) .. "|" .. tostring(book.size)
        if read_cache[cache_key] == nil then read_cache[cache_key] = (ctx.read_info and ctx.read_info(book)) or false end
        BookMenu._show(ctx, group, reopen, leave, read_cache[cache_key] or nil)
    end
    local cache_key = where(book) .. "|" .. tostring(book.size)
    if read_cache[cache_key] ~= nil or not env.with_progress then show()
    else env.with_progress("Reading the book\226\128\166", show) end
end

function BookMenu.clear_cache() read_cache = {} end

function BookMenu._show(ctx, group, reopen, leave, info)
    local GameDetails = require("goreader.ui.gamedetails")
    local env = ctx.env
    local book = group.book
    local key = BookMenu.key(book)
    local win
    local function chips()
        local out = {}
        for _, t in ipairs(ctx.tags:all()) do out[#out + 1] = { id = t.id, label = t.label, mark = t.id, selected = ctx.tags:has(key, t.id) } end
        return out
    end
    local function state()
        return { title = (BookMenu.shown(ctx, book, info)), lines = BookMenu.lines(ctx, group, info), marks = BookMenu.marks(ctx, book), tags = chips() }
    end
    local function files_text()
        local out = {}
        for _, c in ipairs(group.copies) do out[#out + 1] = (where(c) or "?") end
        return out
    end
    local function ask_delete()
        local copies = group.copies
        local choices = {}
        for i, c in ipairs(copies) do
            choices[#choices + 1] = { i, "Delete " .. ((where(c) or "?"):match("([^/]+)$") or "?") .. "  (" .. Booklist.size_text(c.size) .. (c.prepared and ", GOReader's copy" or "") .. ")" }
        end
        if #copies > 1 then choices[#choices + 1] = { "all", "Delete all " .. #copies .. " copies" } end
        choices[#choices + 1] = { "cancel", "Cancel" }
        env.choice_dialog("Delete \"" .. (BookMenu.shown(ctx, book, info)) .. "\"?", choices, function(id)
            if id == nil or id == "cancel" then return BookMenu.open(ctx, group, reopen, leave) end
            local victims = {}
            if id == "all" then for _, c in ipairs(copies) do victims[#victims + 1] = c end else victims[1] = copies[id] end
            local ConfirmBox = require("ui/widget/confirmbox")
            local names = {}
            for _, c in ipairs(victims) do names[#names + 1] = where(c) end
            UIManager:show(ConfirmBox:new{
                text = "Delete " .. table.concat(names, "\n") .. "\n\nThe file is removed from the Kobo. This cannot be undone.",
                ok_text = "Delete",
                cancel_callback = function() BookMenu.open(ctx, group, reopen, leave) end,
                ok_callback = function()
                    local failed
                    for _, c in ipairs(victims) do
                        local ok, why = ctx.remove(where(c))
                        if not ok then failed = tostring(why) end
                    end
                    env.info(failed and ("Not all could be deleted (" .. failed .. ").") or "Deleted.", 3)
                    reopen()
                end,
            })
        end, function() BookMenu.open(ctx, group, reopen, leave) end)
    end
    -- the second window: the title and the author shown for the book (the file is not changed)
    local function edit()
        local Multi = require("ui/widget/multiinputdialog")
        local title, author = BookMenu.shown(ctx, book, info)
        local dlg
        local function done() UIManager:close(dlg) end
        dlg = Multi:new{
            title = "Title and author shown for this book",
            fields = { { text = title, hint = "Title" }, { text = author or "", hint = "Author" } },
            buttons = {{
                { text = "Cancel", callback = done },
                { text = "What the file says", callback = function()
                    done(); ctx.meta:clear(key); win:set(state())
                end },
                { text = "Save", is_enter_default = true, callback = function()
                    local f = dlg:getFields()
                    done()
                    local ok, err = ctx.meta:set(key, f[1], f[2])
                    if not ok then env.info("Not kept (" .. tostring(err) .. ")", 3) end
                    win:set(state())
                end },
            }},
        }
        UIManager:show(dlg)
        dlg:onShowKeyboard()
    end
    local s = state()
    win = GameDetails:new{
        title = s.title, lines = s.lines, marks = s.marks, tags = s.tags,
        cover = function(w, h) return ctx.cover(book, w, h) end,
        buttons = { { "open", "Open" }, { "edit", "Edit\226\128\166" }, { "delete", "Delete" }, { "close", "Close" } },
        on_toggle = function(id)
            local ok, err = ctx.tags:toggle(key, id)
            if not ok then env.info("The tag could not be kept (" .. tostring(err) .. ")", 3); return end
            win:set(state())
        end,
        on_add = function()
            env.text_dialog("New tag", "", "Add", function(text)
                if text and text:match("%S") then
                    local made, why = ctx.tags:add_custom(text)
                    if made then ctx.tags:set(key, made, true); win:set(state())
                    else env.info("Not added: " .. tostring(why), 3) end
                end
            end, false)
        end,
        on_action = function(id)
            if id == "open" then
                if leave then leave() end
                ctx.open(book)
            elseif id == "edit" then UIManager:show(win); edit()        -- the book's window stays up under the edit window
            elseif id == "delete" then ask_delete()
            else reopen() end
        end,
        on_close = reopen,
    }
    UIManager:show(win)
end

return BookMenu

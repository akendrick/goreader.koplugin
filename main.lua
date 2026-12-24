--[[
    GOReader - KOReader plugin entry point.

    In the book reader: taps on a prepared Go book's diagrams open the
    interactive board (goreader.ui.diagramview).
--]]

local WidgetContainer = require("ui/widget/container/widgetcontainer")
local UIManager       = require("ui/uimanager")
local InfoMessage     = require("ui/widget/infomessage")
local logger          = require("logger")
local _               = require("gettext")

local Booklist = require("goreader.book.booklist")
local Env = require("goreader.app.env")
local Prepare = require("goreader.book.prepare")
local Gobooks = require("goreader.book.gobooks")

local GOReader = WidgetContainer:extend{
    name = "goreader",
    is_doc_only = false,
}

-- The Elipsa's way of reading a Go book (page taps like any other book, popups that close easily)
local function large_layout() return require("goreader.app.device_profile").large() end

function GOReader:init()
    self.side_cache = {}
    local pok, profile = pcall(Env.device_profile)             -- which Kobo this is: written to the log only, for now
    if pok and profile then
        logger.info("GOReader: " .. require("goreader.app.device_profile").describe(profile))
    end
    local mok, mwhy = pcall(Env.migrate_root)                 -- files of an older version move to the hidden folder, once
    if not mok then logger.warn("GOReader: moving files failed: " .. tostring(mwhy)) end
    require("goreader.ui.boardview").show_coordinates = function() return Env.coordinates_on() end
    if self.ui.document then self:_leave_dgs() end            -- a book opened (from anywhere): DGS does not come back over it
    Env.safe("open go books in goreader", function() self:_install_open_redirect() end)
    self:_set_topbar_hooks()
    self:_register_zen()                                      -- ZenOS's Home, when ZenOS is already up (else onZenOSReady)
    if self.ui.menu then self.ui.menu:registerToMainMenu(self) end
    local ok, Dispatcher = pcall(require, "dispatcher")
    if ok then                                  -- a gesture/shortcut action: "Open GOReader books"
        Dispatcher:registerAction("goreader_home", {
            category = "none", event = "OpenGOReader", title = _("Open GOReader"), general = true })
        Dispatcher:registerAction("goreader_books", {
            category = "none", event = "OpenGOReaderBooks", title = _("Open Go books"), general = true })
        -- bind this to any gesture (Settings > Taps and gestures) to leave a Go book
        Dispatcher:registerAction("goreader_exit_book", {
            category = "none", event = "GOReaderExitBook", title = _("Go book: close / exit"), reader = true })
    end
    if self.ui.document and self.ui.link then self:_hook_links() end
    if self.ui.document and large_layout() and self:_is_listed_book() then self:_add_note_button() end
    if self:_is_go_book() then
        if not large_layout() then
            self:_register_exit_zone()
            self:_install_corner_intercept()
        else                                    -- the Elipsa leaves a Go book the way it leaves any book; the menu icon in a corner opens the menu
            Env.safe("go book corner", function() self:_install_hot_corner() end)
        end
    elseif not self.ui.document then
        self:_run_pending()
    end
end

-- ---------------------------------------------------------------------------
-- Leaving a Go book: tap the top-right corner
-- ---------------------------------------------------------------------------

-- Prepared Go books carry "(GOReader)" in their name, or live in the GOReader books folder
function GOReader:_is_go_book()
    local doc = self.ui and self.ui.document
    if not (doc and type(doc.file) == "string") then return false end
    return doc.file:find("(GOReader)", 1, true) ~= nil or doc.file:find("/.goreader/books/", 1, true) ~= nil
        or doc.file:find("/GOReader/books/", 1, true) ~= nil
end

-- The top-right corner: where a tap leaves the book
GOReader.CORNER = { x = 0.84, y = 0.07 }

function GOReader:_in_corner(pos)
    if type(pos) ~= "table" or not pos.x or not pos.y then return false end
    local Screen = require("device").screen
    return pos.x >= Screen:getWidth() * GOReader.CORNER.x and pos.y <= Screen:getHeight() * GOReader.CORNER.y
end

--[[ KOReader decides what a tap does by walking an ordered list of "touch zones";
     the order depends on which plugin registered what, and other zones (gestures,
     menu, links) can come first. Taking the tap in the reader's own gesture handler
     does not depend on that order. ]]
function GOReader:_install_corner_intercept()
    local ui, plugin = self.ui, self
    if ui._goreader_intercept then return end
    local original = ui.onGesture
    if type(original) ~= "function" then return end
    ui._goreader_intercept = true
    ui.onGesture = function(this, ev, ...)
        if type(ev) == "table" and ev.ges == "tap" and plugin:_in_corner(ev.pos) then
            logger.info("GOReader: corner tap, opening the exit dialog")
            plugin:showExitDialog()
            return true
        end
        return original(this, ev, ...)
    end
    logger.info("GOReader: exit corner installed")
end

--[[ The hot corner of a Go book (Elipsa): GOReader's menu icon in a corner (Settings > Go book corner), whose tap opens the menu over the
     page (its last tile, Exit book, closes the book and comes back to KOReader's own main page). Tiles open their screens over the book and come back to it; "Go books" closes the book first (a reader cannot open a second
     book while one is open). ]]
function GOReader:_install_hot_corner()
    local Screen = require("device").screen
    local Kit = require("goreader.ui.kit")
    local MenuTiles = require("goreader.ui.menutiles")
    local plugin = self
    local ok = require("goreader.book.hotcorner").install{
        ui = self.ui, Screen = Screen, Kit = Kit, mm = Kit.mm, logger = logger,
        settings = function() return Env.settings() end,
        draw = function(bb, x, y, size) require("goreader.ui.topbar").glyph(bb, "boardmenu", x, y, size) end,
        open_menu = function()
            local now = os.time()
            if plugin.corner_menu_at and now - plugin.corner_menu_at < 1 then return end      -- one tap, one menu
            plugin.corner_menu_at = now
            local items = plugin:_menu_tiles(function() end, function() plugin:leaveBook("books") end, function() plugin:leaveBook("manager") end)
            if #items > 0 then UIManager:show(MenuTiles:new{ items = items }) end
        end,
    }
    logger.info("GOReader: go book corner " .. (ok and "installed" or "not available"))
end

function GOReader:onGOReaderExitBook()
    self:showExitDialog()
    return true
end

local EXIT_OVERRIDES = {
    "tap_top_left_corner", "tap_top_right_corner", "tap_left_bottom_corner", "tap_right_bottom_corner",
    "readerfooter_tap", "readerconfigmenu_ext_tap", "readerconfigmenu_tap", "readermenu_ext_tap", "readermenu_tap",
    "tap_forward", "tap_backward",
}

function GOReader:_register_exit_zone()
    if not self.ui.registerTouchZones then return end
    self.ui:registerTouchZones({ {
        id = "goreader_exit_corner", ges = "tap",
        screen_zone = { ratio_x = 0.84, ratio_y = 0, ratio_w = 0.16, ratio_h = 0.07 },
        overrides = EXIT_OVERRIDES,
        handler = function() self:showExitDialog(); return true end,
    } })
    logger.info("GOReader: exit corner zone registered")
end

function GOReader:showExitDialog()
    local now = os.time()
    if self.exit_shown_at and now - self.exit_shown_at < 1 then return end     -- one tap, one dialog
    self.exit_shown_at = now
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    local function choose(what)
        return function()
            UIManager:close(dialog)
            self:leaveBook(what)
        end
    end
    dialog = ButtonDialog:new{
        title = _("Go book"),
        buttons = {
            { { text = _("Close book, back to the Go books list"), callback = choose("books") } },
            { { text = _("Close book, back to GOReader"), callback = choose("home") } },
            { { text = _("Exit KOReader"), callback = choose("quit") } },
            { { text = _("Keep reading"), callback = choose(nil) } },
        },
    }
    UIManager:show(dialog)
    return dialog
end

-- Closing the book destroys this plugin instance; the choice is carried to the
-- next one (created with the file manager) in the Env module.
function GOReader:leaveBook(what)
    if not what then return end
    if what == "quit" then
        local Event = require("ui/event")
        UIManager:broadcastEvent(Event:new("Exit"))
        return
    end
    Env.pending = (what ~= "manager") and what or nil          -- "manager": just close the book, to KOReader's own main page
    if self.ui.onHome then self.ui:onHome() else self.ui:onClose() end
end

function GOReader:_run_pending()
    local what = Env.pending
    if not what then return end
    Env.pending = nil
    UIManager:scheduleIn(0.4, function()
        if what == "books" then self:showBookList() else self:showHome() end
    end)
end

-- ---------------------------------------------------------------------------
-- Go Notes: capturing from a book, and going back to the place
-- ---------------------------------------------------------------------------

-- A Go book: one we prepared, or one in the Go books list (read as it is)
function GOReader:_is_listed_book()
    if self:_is_go_book() then return true end
    local file = self.ui and self.ui.document and self.ui.document.file
    if not file then return false end
    local ok, books = pcall(self._saved_books, self)
    for _, b in ipairs(ok and books or {}) do
        if b.path == file or b.source == file then return true end
    end
    return false
end

function GOReader:_note_book()
    local doc = self.ui.document
    local title = self.ui.doc_props and self.ui.doc_props.title
    if not title or title == "" then title = Booklist.title(doc.file:match("([^/]+)$")) end
    return { title = title, path = doc.file }
end

-- Where in the book a position is: chapter title and the paragraphs around it
function GOReader:_note_place(position)
    local doc, chapter, context = self.ui.document, "", nil
    if position and self.ui.toc then
        local ok, t = pcall(self.ui.toc.getTocTitleByPage, self.ui.toc, position)
        if ok and type(t) == "string" then chapter = t end
    end
    if position and doc.getTextFromXPointer then
        context = require("goreader.book.highlights").context(position, function(xp) return doc:getTextFromXPointer(xp) end)
    end
    return chapter, context
end

function GOReader:noteFromHighlight(highlight)
    local sel = highlight.selected_text
    if not (sel and sel.text and sel.text ~= "") then return end
    local chapter, context = self:_note_place(sel.pos0)
    local fields = { book = self:_note_book(), chapter = chapter, context = context, position = sel.pos0, quote = sel.text }
    highlight:onClose()
    self:_apps().notes:capture(fields)
end

function GOReader:_add_note_button()
    local menu = self.ui.highlight
    if not (menu and menu.addToHighlightDialog) then return end
    local plugin = self
    menu:addToHighlightDialog("12_goreader_note", function(this)
        return { text = _("Add to Go Notes"), callback = function()
            Env.safe("add to go notes", function() plugin:noteFromHighlight(this) end)
        end }
    end)
end

local function goto_position(ui, position)
    local Event = require("ui/event")
    if type(position) == "number" then ui:handleEvent(Event:new("GotoPage", position))
    elseif type(position) == "string" then ui:handleEvent(Event:new("GotoXPointer", position)) end
end

-- Open a book at a saved place (now, if it is the book already open)
function GOReader:openBookAt(path, position)
    if self.ui.document and self.ui.document.file == path then return goto_position(self.ui, position) end
    Env.goto_after_open = position and { path = path, position = position } or nil
    self:openBook(path)
end

function GOReader:onReaderReady()
    local want = Env.goto_after_open
    if not (want and self.ui.document and self.ui.document.file == want.path) then return end
    Env.goto_after_open = nil
    local ui = self.ui
    UIManager:scheduleIn(0.3, function() goto_position(ui, want.position) end)
end

-- ---------------------------------------------------------------------------
-- Book mode: figures
-- ---------------------------------------------------------------------------

-- The side file for a chapter, read from the open book
function GOReader:_side_text(key)
    if self.side_cache[key] then return self.side_cache[key] end
    local path = Prepare.side_path(key)
    local text
    local doc = self.ui.document
    if doc and doc.getDocumentFileContent then
        local ok, data = pcall(doc.getDocumentFileContent, doc, path)
        if ok and type(data) == "string" and #data > 0 then text = data end
    end
    if not text and doc and doc.file then                    -- fall back to reading the zip ourselves
        local ok, Archiver = pcall(require, "ffi/archiver")
        if ok then
            local reader = Archiver.Reader:new()
            if reader:open(doc.file) then
                local data = reader:extractToMemory(path)
                reader:close()
                if data and #data > 0 then text = data end
            end
        end
    end
    if text then self.side_cache[key] = text end
    return text
end

function GOReader:_hook_links()
    local plugin = self
    local link = self.ui.link
    local original = link.onGotoLink
    link.onGotoLink = function(l, lnk, ...)
        local url = type(lnk) == "table" and lnk.xpointer or nil
        if type(url) == "string" and url:sub(1, #Prepare.SCHEME) == Prepare.SCHEME then
            return plugin:onFigureTapped(url, lnk)
        end
        return original(l, lnk, ...)
    end
    if large_layout() then self:_keep_page_taps() end
    logger.info("GOReader: link hook installed")
end

--[[ Diagrams are links, and KOReader gives a tap on a link priority over turning the page and opening the menu. A Go
     book's diagrams cover much of the page, so only a tap in the middle of the page opens one: the outer quarters
     keep turning pages and the top and bottom eighths keep the menus, as in every other book. ]]
GOReader.DIAGRAM_TAP = { left = 0.25, right = 0.75, top = 0.125, bottom = 0.875 }

function GOReader:_is_reading_tap(pos)
    local Screen = require("device").screen
    local fx, fy = pos.x / Screen:getWidth(), pos.y / Screen:getHeight()
    local z = GOReader.DIAGRAM_TAP
    return fx < z.left or fx >= z.right or fy < z.top or fy >= z.bottom
end

function GOReader:_keep_page_taps()
    local plugin, link = self, self.ui.link
    local original = link.onTap
    if type(original) ~= "function" then return end
    link.onTap = function(l, arg, ges)
        if ges and ges.pos and plugin:_is_reading_tap(ges.pos) then
            local ok, found = pcall(l.getLinkFromGes, l, ges)
            local url = ok and type(found) == "table" and found.xpointer
            -- one of our diagrams: let the tap fall through to the page turn or the menu
            if type(url) == "string" and url:sub(1, #Prepare.SCHEME) == Prepare.SCHEME then return end
        end
        return original(l, arg, ges)
    end
end

function GOReader:onFigureTapped(url, lnk)
    logger.info("GOReader: diagram tapped", url, "a_xpointer", lnk and lnk.a_xpointer, "link_y", lnk and lnk.link_y)
    local key, n = Prepare.parse_link(url)
    if not key then
        UIManager:show(InfoMessage:new{ text = _("GOReader: unreadable diagram link.") })
        return true
    end
    local side = self:_side_text(key)
    if not side then
        UIManager:show(InfoMessage:new{ text = _("GOReader: the diagram data is missing from this book. Prepare it again.") })
        return true
    end
    local xml = Prepare.figure_from_side(side, n)
    local spec, why = xml and Gobooks.parse_figure(xml)
    if not spec then
        UIManager:show(InfoMessage:new{ text = _("GOReader: cannot read this diagram: ") .. tostring(why or "not found") })
        return true
    end

    -- where the diagram is on the screen (top edge), if KOReader can tell us
    local top
    if lnk and lnk.a_xpointer and self.ui.document.getScreenPositionFromXPointer then
        local ok, y = pcall(self.ui.document.getScreenPositionFromXPointer, self.ui.document, lnk.a_xpointer)
        if ok and type(y) == "number" then top = y end
    end
    top = top or (lnk and lnk.link_y and (lnk.link_y - 100)) or nil

    local DiagramView = require("goreader.ui.diagramview")
    local on_note
    if large_layout() then
        on_note = function(frame)
            Env.safe("note from a diagram", function()
                local position = lnk and lnk.a_xpointer
                local chapter, context = self:_note_place(position)
                self:_apps().notes:capture{ book = self:_note_book(), chapter = chapter, context = context,
                    position = position, diagram = { xml = xml, frame = frame, caption = spec.caption or "" } }
            end)
        end
    end
    UIManager:show(DiagramView:new{ spec = spec, top = top, easy_close = large_layout(), on_note = on_note }, large_layout() and "partial" or nil)
    return true
end

-- ---------------------------------------------------------------------------
-- Go books list (works even when KOReader shows a virtual library, not folders)
-- ---------------------------------------------------------------------------

-- A Go book opens in GOReader (prepared, with live diagrams) however it is opened: file browser, ZenOS, history
function GOReader:_install_open_redirect()
    local ok, ReaderUI = pcall(require, "apps/reader/readerui")
    if not ok then return end
    require("goreader.book.open_redirect").install{
        ReaderUI = ReaderUI, Env = Env, root = Env.ROOT, books_dir = Booklist.DEFAULT_DIR,
        lfs = require("libs/libkoreader-lfs"), archiver = require("ffi/archiver"),
        library_roots = { require("goreader.services.paths").base(), Booklist.DROP_DIR }, logger = logger,
        UIManager = UIManager, InfoMessage = InfoMessage, enabled = function() return Env.open_go_books_on() end }
end

function GOReader:openBook(path)
    self:_leave_dgs()
    if self.ui.document then
        if self.ui.switchDocument then return self.ui:switchDocument(path) end
        UIManager:show(InfoMessage:new{ text = _("Close the current book first, then open this one.") })
        return
    end
    local ReaderUI = require("apps/reader/readerui")
    ReaderUI:showReader(path)
end

function GOReader:onOpenGOReaderBooks()
    self:showBookList()
    return true
end

local LIBRARY_ROOT = require("goreader.services.paths").base()        -- /mnt/onboard on a Kobo; KOReader's home folder elsewhere
local CACHE_FILE = Env.ROOT .. "/bookcache.json"

local function load_cache() return require("goreader.book.open_redirect").load_cache(Env.ROOT) end
local function save_cache(cache) require("goreader.book.open_redirect").save_cache(Env.ROOT, cache) end

-- No folder to drop Go books into any more: books open from wherever they are (open_redirect) and their prepared copies are kept in
-- the hidden folder. The visible <base>/GOReader folder stays, since Receive games puts files in it.
function GOReader:_make_book_folder(lfs)
    lfs = lfs or require("libs/libkoreader-lfs")
    pcall(function() lfs.mkdir(Env.OLD_ROOT) end)
end

-- Interactive Go books anywhere in the library (found by what is inside them)
function GOReader:_find_books()
    local lfs = require("libs/libkoreader-lfs")
    local LibraryBooks = require("goreader.book.library_books")
    local Archiver = require("ffi/archiver")
    local cache = load_cache()
    self:_make_book_folder(lfs)
    local list, _, info = LibraryBooks.list{ root = LIBRARY_ROOT, extra_roots = { Booklist.DEFAULT_DIR, Booklist.DROP_DIR }, books_dir = Booklist.DEFAULT_DIR, lfs = lfs, archiver = Archiver, cache = cache }
    save_cache(cache)
    self.book_scan = info
    return list
end

--[[ The list of Go books is kept between visits (booklist.json) so opening Go books is instant:
     the library is searched only when you press Scan (or the very first time). A saved entry is
     dropped when its file is gone, and shown as prepared once its prepared copy exists. ]]
local LIST_FILE = Env.ROOT .. "/booklist.json"

function GOReader:_saved_books()
    local json = require("goreader.services.json")
    local f = io.open(LIST_FILE, "rb")
    if not f then return nil end
    local text = f:read("*a"); f:close()
    local ok, t = pcall(json.decode, text)
    if not ok or type(t) ~= "table" then return nil end
    local lfs = require("libs/libkoreader-lfs")
    local out = {}
    for _, b in ipairs(t) do
        if type(b) == "table" and type(b.title) == "string" and type(b.path) == "string" then
            if b.dst then
                local a = lfs.attributes(b.dst)
                if a and a.mode == "file" then                       -- prepared since the list was made
                    local source = b.source
                    b.prepared, b.path, b.size, b.source = true, b.dst, a.size, nil
                    -- made by an older GOReader (diagrams missing their stones): made again from the original, if it is still there
                    local sa = source and lfs.attributes(source)
                    local ok, archiver = pcall(require, "ffi/archiver")
                    local stale = ok and require("goreader.book.library_books").is_stale(b.dst, archiver)
                    if stale and sa and sa.mode == "file" then b.prepared, b.source, b.path = false, source, source end
                end
            end
            local where = b.prepared and b.path or (b.source or b.path)
            local a = lfs.attributes(where)
            if a and a.mode == "file" then out[#out + 1] = b end   -- still there
        end
    end
    return out
end

function GOReader:_save_books(list)
    local json = require("goreader.services.json")
    local f = io.open(LIST_FILE, "wb")
    if f then f:write(json.encode(list)); f:close() end
end

-- Open a book; an original is prepared first (a copy is written, the original is never changed)
function GOReader:openBookEntry(book)
    self:_leave_dgs()
    if book.prepared then return self:openBook(book.path) end
    Env.with_progress(_("Preparing the book…\nThis happens once."), function(progress)
        local lfs = require("libs/libkoreader-lfs")
        lfs.mkdir(Env.ROOT)
        lfs.mkdir(Booklist.DEFAULT_DIR)
        local stats, why = require("goreader.book.library_books").prepare(book.source, book.dst, require("ffi/archiver"), nil, progress)
        if not stats then
            UIManager:show(InfoMessage:new{ text = _("Could not prepare this book: ") .. tostring(why) })
            return
        end
        self:openBook(book.dst)
    end)
end

function GOReader:showBookList(up)
    self:_leave_dgs()
    up = up or function() self:showHome() end
    self:_make_book_folder()
    local books = self:_saved_books()
    if books then return self:_show_book_grid(books, up) end        -- no searching: the list from last time
    Env.with_progress(_("Looking for Go books…"), function() self:_show_book_menu(up) end)
end

-- Search the library now (the Scan button, and the very first visit), save the list and show it
function GOReader:_show_book_menu(up)
    up = up or function() self:showHome() end
    local ok, books = pcall(function() return self:_find_books() end)
    if not ok or type(books) ~= "table" then
        logger.warn("GOReader: library scan failed:", tostring(books))
        -- fall back to the books folder alone
        local lfs = require("libs/libkoreader-lfs")
        books = Booklist.scan(Booklist.DEFAULT_DIR, lfs) or {}
    end
    self:_save_books(books)
    self:_show_book_grid(books, up)
    if #books == 0 and self.book_scan then          -- say where it looked, and where a book can be put
        UIManager:show(InfoMessage:new{ text = require("goreader.book.library_books").nothing_found_text(self.book_scan) })
    end
end

-- What the press-and-hold window of a Go book works with (the Elipsa): its tags, the title and author the reader gave it, its cover
function GOReader:_book_ctx()
    if self._bookctx then return self._bookctx end
    local storage = Env.storage()
    local Tags = require("goreader.services.gametags")
    local lfs = require("libs/libkoreader-lfs")
    self._bookctx = {
        tags = Tags.new(storage, { file = "book_tags.json", built_in = Tags.BOOK_BUILT_IN }),
        meta = require("goreader.services.bookmeta").new(storage),
        cover = function(b, w, h) return require("goreader.app.covers").get(b.source or b.path, w, h) end,
        read_info = function(b)
            local ok, info = pcall(function()
                return require("goreader.book.bookinfo").read(require("ffi/archiver"), b.prepared and b.path or (b.source or b.path))
            end)
            return ok and info or nil
        end,
        attributes = function(p) return lfs.attributes(p) end,
        remove = function(p) return os.remove(p) end,
        open = function(b) self:openBookEntry(b) end,
        env = Env,
    }
    return self._bookctx
end

-- The books as covers: the picture, the (shortened) name and the file size underneath
function GOReader:_show_book_grid(books, up)
    local GridScreen = require("goreader.ui.gridscreen")
    local Covers = require("goreader.app.covers")
    local BookMenu = require("goreader.app.bookmenu")
    local large = require("goreader.app.device_profile").large()
    local ctx = large and self:_book_ctx() or nil
    local items = {}
    local lfs = require("libs/libkoreader-lfs")
    local function reading(b)                    -- KOReader keeps a book's place in a ".sdr" folder beside it
        local a = lfs.attributes((b.path:gsub("%.[eE][pP][uU][bB]$", ".sdr")))
        return a ~= nil and a.mode == "directory"
    end
    for _, group in ipairs(Booklist.group(books, reading)) do        -- one cover per book; List shows every copy
        local b = group.book
        local title, author = (b.title:gsub("%.kepub$", "")), nil
        if ctx then title, author = BookMenu.shown(ctx, b) end          -- the title and author the reader gave it, if any
        local m = ctx and ctx.meta:get(BookMenu.key(b)) or {}
        items[#items + 1] = {
            id = b.path, book = b, group = group, title = title,
            subtitle = ((m.author and author) and (author .. "  ·  ") or "") .. Booklist.size_text(b.size) .. (b.prepared and "" or "  ·  prepares on first open")
                .. (#group.copies > 1 and ("  ·  " .. #group.copies .. " copies") or ""),
            image = function(w, h) return Covers.get(b.source or b.path, w, h) end,
            marks = ctx and BookMenu.marks(ctx, b) or nil,                -- its tags, as pictures on the cover
        }
    end
    local screen
    screen = GridScreen:new{
        title = _("Go books"), items = items, cols = 3, rows = 3, compact = true, page = math.max(1, self.book_page or 1),
        borders = false, title_scale = 0.7, subtitle_scale = 0.5,        -- covers without frames, smaller captions
        portrait = large and 1.45 or nil,                                -- the Elipsa: upright covers, the title below
        -- press and hold: the cover, everything about the book, its tags, Edit, Delete (the page stays up behind the window)
        on_hold = large and function(item)
            self.book_page = screen.page
            BookMenu.open(ctx, item.group, function() UIManager:close(screen); self:showBookList(up) end, function() UIManager:close(screen) end)
        end or nil,
        empty_text = _("No Go books yet. Open a Go book from the file browser or ZenOS, then press Scan."),
        buttons = { { id = "scan", label = _("Scan") }, { id = "list", label = _("List") } },
        on_select = function(item)
            self.book_page = screen.page
            Env.safe("open book", function() self:openBookEntry(item.book) end)
        end,
        on_button = function(id)
            self.book_page = screen.page
            if id == "scan" then
                Env.with_progress(_("Looking for Go books…"), function() self:_show_book_menu(up) end)
            else
                self:_show_book_list(books, function() self:_show_book_grid(books, up) end)
            end
        end,
        on_close = function() self.book_page = 1; up() end,
    }
    UIManager:show(screen)
    UIManager:setDirty(nil, "full")
end

-- The same books as a plain list (the pictures are skipped)
function GOReader:_show_book_list(books, up)
    local Menu = require("ui/widget/menu")
    local BookMenu = require("goreader.app.bookmenu")
    local large = require("goreader.app.device_profile").large()
    local ctx = large and self:_book_ctx() or nil
    local rows = Booklist.menu_items(books)
    if ctx then                                           -- the title the reader gave a book
        for _, row in ipairs(rows) do
            local title = BookMenu.shown(ctx, row.book)
            row.text = title .. (row.book.prepared and "" or (row.book.source and "  (prepares on first open)" or "  (not prepared)"))
        end
    end
    local menu
    menu = Menu:new{
        title = _("Go books"),
        item_table = rows,
        onMenuHold = ctx and function(_, item)
            if not item.book then return end
            BookMenu.open(ctx, { book = item.book, copies = { item.book } },
                function() UIManager:close(menu); self:_show_book_list(self:_saved_books() or books, up) end,
                function() UIManager:close(menu) end)
        end or nil,
        covers_fullscreen = true,
        is_borderless = true,
        is_popout = false,
        title_multilines = true,
        onMenuSelect = function(_, item)
            UIManager:close(menu)
            Env.safe("open book", function() self:openBookEntry(item.book or { prepared = true, path = item.path }) end)
        end,
        close_callback = function() UIManager:close(menu); up() end,
    }
    UIManager:show(menu)
end

-- ---------------------------------------------------------------------------
-- Menu
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- The home window: where leaving any game or list brings you back to
-- ---------------------------------------------------------------------------

function GOReader:_apps()
    if not self.apps then
        local home = function() self:showHome() end
        local function exit()                                        -- the Home icon on DGS and OGS pages: out of GOReader, to KOReader's main page
            self:_close_tiles()
            if self.ui.document then self:leaveBook("manager") end
        end
        self.apps = {
            dgs = require("goreader.app.dgs_app").new{ home = home, exit = exit },
            ogs = require("goreader.app.ogs_app").new{ home = home },
            review = require("goreader.app.review_app").new{ home = home },
            sgf = require("goreader.app.sgf_app").new{ home = home },
            ogsplay = require("goreader.app.ogs_play_app").new{ home = home, exit = exit },
            vs = require("goreader.app.vs_app").new{ home = home },
            joseki = require("goreader.app.joseki_app").new{ home = home },
            problems = require("goreader.app.problems_app").new{ home = home },
            quick = require("goreader.app.quick_messages_app").new{ home = home },
            notes = require("goreader.app.notes_app").new{ home = home,
                books = function() return self:_saved_books() or Booklist.scan(Booklist.DEFAULT_DIR, require("libs/libkoreader-lfs")) or {} end,
                open_book = function(path, position) self:openBookAt(path, position) end },
        }
        -- watching belongs to the OGS section: its pages have the OGS menu too
        local ogs, play = self.apps.ogs, self.apps.ogsplay
        ogs.section = function() return play:section(false) end
        ogs.home_action = function() return play:home_action() end
        play.watcher = ogs
    end
    return self.apps
end

--[[ Settings. The Forma keeps its one flat page (its screens are frozen). The Elipsa has two pages: Game play (what the board
     and the games do) and More (the ZenOS widget, sign-ins, the connection test, Go books, receiving games), beside Wi-Fi, Optional features and the Go book corner. ]]
function GOReader:_settings_tree(apps)
    local function leaf(text, icon, what, run, extra)
        local n = { text = text, icon = icon, what = what, run = run }
        for k, v in pairs(extra or {}) do n[k] = v end
        return n
    end
    local zen = leaf("ZenOS widget", "gear", "zenos widget", function(up) up(); self:choose_zen_items() end,
        { only_if = function() return require("goreader.app.zen").register_hook() ~= nil end })      -- only with ZenOS installed: what GOReader's widget on its Home shows
    local wifi = leaf("Wi-Fi", "wifi", "wi-fi", function(up) up(); Env.show_wifi_networks() end)
    local refresh = leaf("Screen refresh", "refresh", "screen refresh", function(up) up(); Env.set_refresh_every() end)
    local coords = leaf("Board coordinates", "coordinates", "board coordinates", function(up) up(); Env.set_coordinates() end)
    local pause = leaf("Button pause", "pause", "button pause", function(up) up(); Env.set_button_pause() end)
    local quick = leaf("Quick messages", "chat", "quick messages", function(up) apps.quick:open(up) end)
    local forget = leaf("Forget sign-ins", "lock", "forget sign-ins", function(up) up(); Env.forget_logins() end)
    local features = leaf("Optional features", "switch", "optional features", function(up) up(); Env.set_features() end)
    local awake = leaf("Keep awake", "sun", "keep awake", function(up) up(); Env.set_keep_awake() end)
    local test = leaf("Connection test", "check", "ogs test", function(up) apps.ogs:connection_test(up) end)
    local books = leaf("Use GOReader for all Go Books", "book", "open go books", function(up) up(); Env.set_open_go_books() end)
    local corner = leaf("Go book corner", "boardmenu", "go book corner", function(up) up(); Env.set_hot_corner() end, { large_only = true })
    local side = leaf("Board-side moves", "play", "board-side moves", function(up) up(); Env.set_side_move() end, { large_only = true })
    if not large_layout() then
        return { zen, wifi, refresh, coords, pause, quick, forget, features, awake, test, books, corner, side }
    end
    -- the LocalSend plugin's receiver (games sent from a phone go to the import folder): only when the plugin is there; a tap
    -- switches it on (and, while it is on, offers to switch it off)
    local receive = leaf("Receive games", "localsend", "receive games", function(up) self:toggleLocalSend() end,
        { only_if = function() return self:_localsend() ~= nil end })
    return {
        { text = "Game play", icon = "play", children = { coords, side, awake, quick, refresh, pause } },
        { text = "More", icon = "more", children = { zen, forget, test, books, receive } },
        wifi, features, corner,
    }
end

--[[ Everything GOReader can do, as a tree: the home tiles, the second-level tiles and the
     KOReader menu all come from this. A leaf has run(up): `up` brings the screen it was
     opened from back, so every exit goes up exactly one level. A node has children. ]]
function GOReader:_tree()
    local apps = self:_apps()
    local function sgf(mode) return function(up) apps.sgf:open(up, mode) end end
    return {
        { text = "Play", icon = "play", children = {
            { text = "SGF editor", icon = "pencil", what = "sgf editor", run = sgf("record") },
            { text = "vs Player", icon = "players", what = "vs player", run = sgf("play") },
            { text = "vs Computer", icon = "computer", what = "play the computer", run = function(up) apps.vs:open(up) end },
        } },
        -- the large layout opens your OGS games, with Find a game, Watch, Chat and the rest in that page's corner menu
        large_layout() and { text = "OGS", icon = "goboard", what = "ogs", run = function(up) apps.ogsplay:open_home(up) end }
        or { text = "OGS", icon = "ogs", children = {
            { text = "Play", icon = "play", what = "play on ogs", run = function(up) apps.ogsplay:open(up) end },
            { text = "Watch", icon = "eye", what = "watch ogs", run = function(up) apps.ogs:choose_filter(up) end },
            { text = "Chat", icon = "chat", what = "ogs chat", run = function(up) apps.ogs:listen_room(nil, up) end },
        } },
        { text = large_layout() and "DGS" or "Dragon Go Server", icon = large_layout() and "board2d" or "dragon", what = "dragon go server", feature = "features.dgs", run = function(up) apps.dgs:open(up) end },
        { text = large_layout() and "KIFU" or "Saved games", icon = large_layout() and "kifu" or "document", what = "saved games", run = function(up) apps.review:open_library(up) end },
        { text = "Go books", icon = large_layout() and "gobooks" or "book", what = "books", run = function(up) self:showBookList(up) end },
        { text = "Go Notes", icon = "bowl", what = "go notes", large_only = true, run = function(up) apps.notes:open(up) end },
        -- Wi-Fi in the header: black when it is on, light gray when it is off; a tap switches it
        { text = "Wi-Fi switch", icon = "wifi", what = "wi-fi switch", large_only = true, header = true, header_only = true,
          state = function() return { tint = (not Env.wifi_on()) and "light" or nil } end,
          run = function(up) Env.toggle_wifi() end },
        { text = "Joseki", icon = "corner", what = "joseki", feature = "features.joseki", run = function(up) apps.joseki:open(up) end },
        -- shelved for now (the code is kept): set shelved = false to bring the tile back
        { text = "Go problems", icon = "puzzle", what = "problems", shelved = true, run = function(up) apps.problems:open(up) end },
        { text = "Settings", icon = "gear", header = true, children = self:_settings_tree(apps) },
    }
end

-- Is this entry shown? Not when shelved, nor when it belongs to an optional feature that is off
function GOReader._offered(node)
    if node.shelved then return false end
    if node.only_if and not node.only_if() then return false end
    if node.large_only and not large_layout() then return false end
    if node.feature and not Env.feature_on(node.feature) then return false end
    return true
end

-- Show one level of the tree as tiles. `parent_up` returns to the level above (nil at the top).
function GOReader:_close_tiles()
    for i = #(self.tile_stack or {}), 1, -1 do
        local s = self.tile_stack[i]
        if not s.closed then s.closed = true; UIManager:close(s) end
    end
    self.tile_stack, self.home_screen = {}, nil
end

--[[ `stacked`: this level goes on top of the one above it, which stays. A GOReader screen stays on the screen under
     whatever it opens (a list of games, a message while they load), so that is what shows meanwhile, not KOReader's
     own main screen; closing what was opened shows it again. ]]
function GOReader:showTiles(nodes, title, parent_up, stacked)
    if not stacked then self:_close_tiles() end
    self.tile_stack = self.tile_stack or {}
    local TileScreen = require("goreader.ui.tilescreen")
    local tiles, header_items = {}, {}
    for _, n in ipairs(nodes) do
        if GOReader._offered(n) then
            if n.header and large_layout() and not parent_up then
                -- the Elipsa's home page keeps these in its top strip, beside the cross, not as tiles
                header_items[#header_items + 1] = { id = tostring(#header_items + 1), picture = n.icon, node = n, state = n.state }
            else
                tiles[#tiles + 1] = { id = #tiles + 1, label = n.text, icon = n.icon, node = n }
            end
        end
    end
    local screen
    -- "back to this level": it is still there under whatever was opened; if it was closed meanwhile, it is shown again
    local function here()
        if screen and not screen.closed then UIManager:setDirty(screen, "ui"); return screen end
        return self:showTiles(nodes, title, parent_up, stacked)
    end
    screen = TileScreen:new{
        title = title, tiles = tiles, cols = 4, rows = 4, keep = true,
        on_back = parent_up,
        on_close = function()
            for i = #self.tile_stack, 1, -1 do                       -- this one, and any level already closed
                if self.tile_stack[i] == screen or self.tile_stack[i].closed then table.remove(self.tile_stack, i) end
            end
            self.home_screen = self.tile_stack[#self.tile_stack]
        end,
        header_items = header_items,
        on_select = function(tile)
            local node = tile.node
            self:_leave_dgs()
            if node.children then
                self:showTiles(node.children, node.text, here, true)
            else
                Env.safe(node.what, function() node.run(here) end)
            end
        end,
    }
    screen.on_header = function(item)
        screen.on_select(item)
        screen:refresh_soon()                       -- the switch it flipped shows in the header
    end
    table.insert(self.tile_stack, screen)
    self.home_screen = screen
    UIManager:show(screen)
    UIManager:setDirty(nil, "full")
    return screen
end

-- The home screen: the top level of the tree
-- The LocalSend add-on (localsend.koplugin) as KOReader holds it: the UI keeps every plugin under its name
function GOReader:_localsend()
    -- KOReader wraps a plugin's event handlers ("onToggleLocalSend") in a table that can be called, so a handler is a
    -- function or such a table
    local function callable(f)
        if type(f) == "function" then return true end
        local mt = type(f) == "table" and getmetatable(f)
        return type(mt) == "table" and mt.__call ~= nil
    end
    local function usable(w)
        return type(w) == "table" and callable(w.isRunning) and callable(w.onToggleLocalSend) and not w.recovery_mode
    end
    -- KOReader's own list of the plugins it has started: keyed by the plugin's folder name, "localsend"
    -- (any capitalisation is accepted)
    local ok, loader = pcall(require, "pluginloader")
    if ok and type(loader) == "table" and type(loader.loaded_plugins) == "table" then
        for name, w in pairs(loader.loaded_plugins) do
            if tostring(name):lower() == "localsend" and usable(w) then return w end
        end
    end
    -- else the widgets the UI holds (it names them "localsend", and renames the widget "filemanagerlocalsend" or similar)
    local ui = self.ui
    if type(ui) ~= "table" then return nil end
    for _, w in ipairs({ ui.localsend or false, ui.LocalSend or false, (type(ui.plugins) == "table" and (ui.plugins.localsend or ui.plugins.LocalSend)) or false }) do
        if usable(w) then return w end
    end
    for _, w in ipairs(ui) do
        if usable(w) and tostring(w.name):lower():find("localsend", 1, true) then return w end
    end
end

-- Receive games: switch LocalSend's receiver on (asking for Wi-Fi if needed); when it is already on, offer to
-- switch it off again. Says so if the add-on is not installed or is switched off.
function GOReader:toggleLocalSend()
    local ls = self:_localsend()
    if not ls then
        local names = {}
        local ok, loader = pcall(require, "pluginloader")
        if ok and type(loader) == "table" and type(loader.loaded_plugins) == "table" then
            for k in pairs(loader.loaded_plugins) do names[#names + 1] = tostring(k) end
            table.sort(names)
        end
        local why = {}
        local found = ok and type(loader) == "table" and type(loader.loaded_plugins) == "table" and loader.loaded_plugins.localsend
        if found then
            why[#why + 1] = "loader entry: isRunning=" .. type(found.isRunning) .. " onToggleLocalSend=" .. type(found.onToggleLocalSend)
                .. (type(found.onToggleLocalSend) == "table" and (getmetatable(found.onToggleLocalSend) and " (metatable)" or " (no metatable)") or "")
                .. " recovery_mode=" .. tostring(found.recovery_mode)
        end
        Env.log("warn", "Receive games: LocalSend not usable; " .. table.concat(why, "; ") .. "; loaded plugins: " .. table.concat(names, ", "))
        Env.info(_("The LocalSend plugin is not installed or is switched off.\nSee Menu > Network > LocalSend."))
        return
    end
    if ls:isRunning() then
        Env.choice_dialog(_("Receiving games with LocalSend"), {
            { "stop", _("Done: stop receiving") },
            { "keep", _("Keep receiving") },
        }, function(choice)
            if choice == "stop" then Env.safe("localsend", function() ls:stop() end) end
        end)
        return
    end
    Env.safe("localsend", function() ls:onToggleLocalSend() end)
end

-- The reader is going to another page: DGS work still under way (Wi-Fi, loading) must not come back over it
function GOReader:_leave_dgs()
    require("goreader.app.dgs_app").abandon()
    require("goreader.app.ogs_play_app").abandon()                -- the OGS page's loading, the same
end

function GOReader:showHome()
    self:_leave_dgs()
    return self:showTiles(self:_tree(), _("GOReader"), nil)
end

function GOReader:onOpenGOReader() self:showHome(); return true end

-- ZenOS (zenos.koplugin), if installed: GOReader as a widget on its Home page (goreader/app/zen.lua)
function GOReader:_register_zen()
    pcall(function() require("goreader.app.zen").register(self) end)
end
function GOReader:onZenOSReady() self:_register_zen() end          -- ZenOS loads after GOReader: it says when it is ready
function GOReader:onZenUIReady() self:_register_zen() end

-- What the widget can show: what the home screen has as tiles (not the icons of its header, nor Settings)
function GOReader:_zen_candidates()
    local out = {}
    for _, n in ipairs(self:_tree()) do
        if GOReader._offered(n) and not n.header and not n.header_only then out[#out + 1] = n end
    end
    return out
end

-- The names the reader has left off the widget (Settings > ZenOS widget); everything else shows, also what comes later
function GOReader:_zen_hidden()
    local hidden = {}
    for _, name in ipairs(Env.settings():get("zen.hidden") or {}) do hidden[name] = true end
    return hidden
end

-- The widget's row. Leaving what is opened from here goes back to ZenOS, so there is nothing to go "up" to.
function GOReader:zen_items()
    local items = {}
    local function back() end
    local hidden = self:_zen_hidden()
    for _, node in ipairs(self:_zen_candidates()) do
        if not hidden[node.text] then
            items[#items + 1] = { label = node.text, icon = node.icon, run = function()
                if node.children then self:showTiles(node.children, node.text, nil)
                else Env.safe(node.what, function() node.run(back) end) end
            end }
        end
    end
    return items
end

-- Settings > ZenOS widget: a tick for each thing on the widget; a tap turns it off or on, and the widget follows
function GOReader:choose_zen_items(done)
    done = done or function() end
    local hidden = self:_zen_hidden()
    local choices = {}
    for _, n in ipairs(self:_zen_candidates()) do
        choices[#choices + 1] = { n.text, (hidden[n.text] and "      " or "\226\156\147  ") .. n.text }
    end
    choices[#choices + 1] = { "__done", "Done" }
    Env.choice_dialog("Show on GOReader's ZenOS widget", choices, function(name)
        if not name or name == "__done" then return done() end
        hidden[name] = (not hidden[name]) or nil
        local list = {}
        for n in pairs(hidden) do list[#list + 1] = n end
        table.sort(list)
        local s = Env.settings()
        s:set("zen.hidden", list)
        s:save()
        self:_register_zen()                                -- ZenOS draws the widget again
        self:choose_zen_items(done)
    end, done)
end

-- What the icon strip along the top of a page does for Home and for Go to…
function GOReader:_set_topbar_hooks()
    local Topbar = require("goreader.ui.topbar")
    Topbar.hooks.home = function() self:showHome() end
    Topbar.hooks.destinations = function() return self:_destinations() end
    Topbar.hooks.menu = function() return self:_menu_tiles() end
end

-- The tiles of the menu at the top right of a page: what the home screen has, with its pictures. Receive games is a switch,
-- so it is thrown without leaving the page.
function GOReader:_menu_tiles(up, books, exit_book)
    local function home() self:showHome() end
    up = up or home
    local function walk(nodes)
        local out = {}
        for _, n in ipairs(nodes) do
            if GOReader._offered(n) and not n.header_only then
                if n.children then
                    out[#out + 1] = { label = n.text, icon = n.icon, children = walk(n.children) }
                else
                    local run = function() self:_leave_dgs(); Env.safe(n.what, function() n.run(up) end) end
                    if books and n.what == "books" then run = books end          -- in a book: close it, then the list
                    out[#out + 1] = { label = n.text, icon = n.icon, stay = n.header or nil, run = run }
                end
            end
        end
        return out
    end
    local out = walk(self:_tree())
    -- in a book: Exit book at the end closes the book and comes back to KOReader's own main page
    if exit_book then out[#out + 1] = { label = _("Exit book"), icon = "exit", run = exit_book } end
    return out
end

-- Every place that can be gone to from any page: Home, then the leaves of the tree (not the settings)
function GOReader:_destinations()
    local out = { { label = _("GOReader home"), run = function() self:showHome() end } }
    local function walk(nodes, group)
        for _, n in ipairs(nodes) do
            if GOReader._offered(n) and not n.header_only then
                if n.children then
                    if n.text ~= "Settings" then walk(n.children, n.text) end
                else
                    out[#out + 1] = {
                        label = (group and (group .. "  ·  ") or "") .. n.text,
                        run = function() self:_leave_dgs(); Env.safe(n.what, function() n.run(function() self:showHome() end) end) end,
                    }
                end
            end
        end
    end
    walk(self:_tree())
    return out
end

-- KOReader lists only the entries named in its menu order: put GOReader at the top of the main list
function GOReader:_put_menu_first()
    for _, name in ipairs({ "ui/elements/filemanager_menu_order", "ui/elements/reader_menu_order" }) do
        local ok, order = pcall(require, name)
        if ok and type(order) == "table" and type(order.main) == "table" then
            local present = false
            for _, id in ipairs(order.main) do if id == "goreader" then present = true end end
            if not present then table.insert(order.main, 1, "goreader") end
        end
    end
end

function GOReader:addToMainMenu(menu_items)
    if not self:_is_go_book() then                 -- one tap: GOReader's own screen, where everything else is
        menu_items.goreader = { text = _("GOReader"), sorting_hint = "main", callback = function() self:showHome() end }
        self:_put_menu_first()
        return
    end
    local subs = {}
    if self:_is_go_book() then                     -- inside a Go book: leaving it comes first
        subs[#subs + 1] = { text = _("Close this book, back to the Go books list"), callback = function() self:leaveBook("books") end }
        subs[#subs + 1] = { text = _("Close this book, back to GOReader"), callback = function() self:leaveBook("home") end }
        subs[#subs + 1] = { text = _("Exit KOReader"), callback = function() self:leaveBook("quit") end }
    end
    local function to_menu(nodes)
        local out = {}
        for _, n in ipairs(nodes) do
            if not GOReader._offered(n) or n.header_only then
                -- shelved, or an optional feature that is switched off, or something that lives only in the header
            elseif n.children then
                out[#out + 1] = { text = n.text, sub_item_table = to_menu(n.children) }
            else
                -- from the KOReader menu, leaving whatever was chosen (or finishing a setting) always lands on the
                -- GOReader tiles, so the menu does not have to be opened again to reach another part
                out[#out + 1] = { text = n.text, callback = function() Env.safe(n.what, function() n.run(function() self:showHome() end) end) end }
            end
        end
        return out
    end
    local home_item = { text = _("GOReader home screen"), callback = function() self:showHome() end }
    subs[#subs + 1] = home_item
    for _, item in ipairs(to_menu(self:_tree())) do subs[#subs + 1] = item end
    -- the function is asked again each time the entry is opened, so turning an optional feature on or
    -- off in Settings shows at once; the table is the fallback
    local function current()
        local fresh = {}
        if self:_is_go_book() then for i = 1, 3 do fresh[i] = subs[i] end end
        fresh[#fresh + 1] = home_item
        for _, item in ipairs(to_menu(self:_tree())) do fresh[#fresh + 1] = item end
        return fresh
    end
    menu_items.goreader = { text = _("GOReader"), sorting_hint = "main", sub_item_table = subs, sub_item_table_func = current }
    self:_put_menu_first()
end

return GOReader

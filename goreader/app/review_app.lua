--[[
    goreader/app/review_app.lua - your saved SGF games: a list (nine to a page,
    searchable) and the review screen with comments, variations, engine
    annotations and your own notes.

    Files live in the hidden folder /mnt/onboard/.goreader/games; drop new ones into the visible
    /mnt/onboard/GOReader/import over USB and they are moved in on opening.
--]]

local UIManager   = require("ui/uimanager")
local Env         = require("goreader.app.env")
local Storage     = require("goreader.services.storage")
local Library     = require("goreader.services.library")
local SGF         = require("goreader.core.sgf")
local Dupes       = require("goreader.core.dupes")
local SGFMerge    = require("goreader.core.sgfmerge")
local ReviewModel = require("goreader.ui.gamemodel")
local Controller  = require("goreader.ui.review_controller")
local GameScreen  = require("goreader.ui.gamescreen")

local AppBase = require("goreader.app.appbase")

local App = {}
App.__index = App

function App.new(opts) return setmetatable({ filter = "", home = opts and opts.home }, App) end

App.go_home = AppBase.go_home

-- The tags of the saved games (kept beside them), the reader's own player names (for sorting by player), and what to ask
-- the library for
function App:tags()
    if not self._tags then self._tags = require("goreader.services.gametags").new(self:storage()) end
    return self._tags
end
function App:my_names()
    local s = Env.settings()
    return { s:get("dgs.user") or "", s:get("ogs.user") or "" }
end
--[[ The Dragon Go Server games that are running now are shown in DGS, not in Saved games (the same file serves both: it is listed here
     again once the game has finished, when DGS no longer lists it). Which are running is what DGS last said (the kept list of games). ]]
function App:active_dgs_filter()
    local ok, games = pcall(function() return require("goreader.core.dgs_store").new{ storage = self:storage() }:load_games() end)
    if not (ok and games) then return nil end
    local active = {}
    for _, g in ipairs(games) do active[tostring(g.id)] = true end
    return function(name)
        local gid = name:match("^dgs%-.*%-(%d+)%.[sS][gG][fF]$")
        return gid ~= nil and active[gid] == true
    end
end
function App:new_library() return Library.new{ storage = self:storage(), tags = self:tags() } end
function App:page_options()
    return { sort = Env.settings():get("library.sort"), filter = self.filter, me = self:my_names(), only = self:selected_marks() }
end
-- The marks that can be chosen to show only the games that have them: the engine's, lines played out, then every tag. Each is
-- { id, label, mark (the picture), selected }.
function App:tag_chips()
    local chips = { { id = "ai-review", label = "AI review", mark = "ai-review" }, { id = "played", label = "Played out", mark = "played" },
                    { id = "copies", label = "Copies", mark = "copies" } }
    for _, t in ipairs(self:tags():all()) do
        if t.id ~= "ai-review" then chips[#chips + 1] = { id = t.id, label = t.label, mark = t.id } end
    end
    for _, c in ipairs(chips) do c.selected = (self.only_marks or {})[c.id] == true end
    return chips
end
function App:selected_marks()
    local out = {}
    for _, c in ipairs(self:tag_chips()) do if c.selected then out[#out + 1] = c.id end end
    return out
end
function App:selected_labels()
    local out = {}
    for _, c in ipairs(self:tag_chips()) do if c.selected then out[#out + 1] = c.label end end
    return table.concat(out, ", ")
end
-- The pop-up behind the funnel on the page of boards. `refresh` shows the games again after a choice.
function App:filter_menu(refresh)
    return {
        chips = self:tag_chips(),
        on_toggle = function(id)
            self.only_marks = self.only_marks or {}
            self.only_marks[id] = (not self.only_marks[id]) or nil
            refresh()
        end,
        on_none = function() self.only_marks = {}; refresh() end,
        on_add = function()
            Env.text_dialog("New tag", "", "Add", function(text)
                if text and text:match("%S") then
                    local made, why = self:tags():add_custom(text)
                    if not made then Env.info("Not added: " .. tostring(why), 3) end
                end
                refresh()
            end, false)
        end,
    }
end

-- What a mark id is called
function App:mark_label(id) return self:tags():label(id) end

App.storage = AppBase.storage

-- Your saved games as a page of boards (about move 40), players' names and the final score
App.GRID_MOVE = 40
-- Games on a page of boards (up to 6 across and 5 down), and rows on a page of the list
App.PER_PAGE_CHOICES = { 1, 2, 4, 6, 9, 12, 16, 20, 25, 30 }
App.LIST_ROW_CHOICES = { 12, 16, 20, 25, 30 }

-- The games to show: the first thing both pages do. Returns the page of games and how many were just imported, or nil when
-- there is nothing to show (the reader is told why, and `up` is called).
function App:load_page(up, keep_empty)
    local storage = self:storage()
    storage:ensure()
    local moved = storage:import_dropped()
    local lib = self:new_library()
    lib:scan{ hide = self:active_dgs_filter() }
    self._lib = lib                                           -- what the copies menus look at
    local page = lib:page(1, 1000, self:page_options())
    if #page.items == 0 then
        local marked = #self:selected_marks() > 0 and #lib.entries > 0 and self.filter == ""
        if marked and keep_empty then return page, moved, lib end         -- the page of boards says so itself
        Env.info(marked and "No games have those marks yet."
            or self.filter ~= "" and ("No games match \"" .. self.filter .. "\".")
            or ("No saved games yet.\nCopy .sgf files to:\n" .. storage.dirs.import))
        self.filter, self.delete_mode, self.grid_page = "", false, 1
        if marked then self.only_marks = {} end
        up()
        return nil
    end
    return page, moved, lib
end

function App:open_library(up)
    up = up or function() self:go_home() end
    local page, moved, lib = self:load_page(up, true)
    if not page then return end
    local GridScreen = require("goreader.ui.gridscreen")
    local large = require("goreader.app.device_profile").large()
    local function item_for(e)
        local who = (Library.latin_only(e.black) ~= "" and Library.latin_only(e.black) or "?") .. " vs "
            .. (Library.latin_only(e.white) ~= "" and Library.latin_only(e.white) or "?")
        if e.black == "" and e.white == "" then who = e.title end
        return {
            id = e.path, entry = e, title = who,
            subtitle = (e.result ~= "" and Library.latin_only(e.result) or "unfinished") .. "  ·  " .. e.size .. "x" .. e.size,
            board = function() return self:thumbnail(e) end, named = true,
            -- the Elipsa: the name over the board, large, and the final score under it
            score = large and (e.result ~= "" and Library.latin_only(e.result) or "unfinished") or nil,
            -- the marks of the game (the engine's bulb, lines played out, commented, pro, your own tags), on the Elipsa
            -- (the Forma's screens are frozen)
            marks = large and e.marks or nil,
        }
    end
    local items = {}
    for _, e in ipairs(page.items) do items[#items + 1] = item_for(e) end
    -- (the Elipsa chooses the games to delete on the page itself; only the Forma's page has a delete mode)
    local delete = self.delete_mode and not large
    local function title_for(n)
        local only = self:selected_labels()
        return delete and "Tap a game to DELETE it" or (n .. (large and " KIFU" or " saved games") .. (self.filter ~= "" and ("  \194\183  \"" .. self.filter .. "\"") or "")
            .. (only ~= "" and ("  \194\183  with: " .. only) or "")
            .. (moved > 0 and ("  \194\183  " .. moved .. " imported") or ""))
    end
    local EMPTY = "No games have those marks yet.\nPress and hold a game to tag it."
    -- the Elipsa: the same page as the Dragon Go Server games (a choice of games per page, no frames, bands, names over the boards)
    local buttons = {
        { id = "search", label = "Search" },
        { id = "delete", label = delete and "Done" or "Delete", icon = delete and "check" or "trash", style = delete and "primary" or nil },
    }
    -- the Elipsa: one button (the four squares) opens a pop-up for the order, the games per page and the list view
    buttons[#buttons + 1] = large and { id = "view", label = "View" } or { id = "list", label = "List" }
    local screen
    -- a tag was chosen (or added): the games again, from this page's own list of games (no new look at the files)
    local function refresh()
        local pg = lib:page(1, 1000, self:page_options())
        local its = {}
        for _, e in ipairs(pg.items) do its[#its + 1] = item_for(e) end
        screen.title = title_for(#its)
        screen:set_items(its, #its == 0 and EMPTY or nil)
        screen:set_filter(self:filter_menu(refresh))
    end
    screen = GridScreen:new{
        per_page = large and Env.settings():get("library.per_page") or nil, borders = not large, checker = large,
        on_view = function() self.grid_page = 1; self:view_options(up) end,
        -- press and hold: everything about the game, its tags, open, delete
        on_hold = function(item)
            self.grid_page = screen.page
            -- the window opens over this page; when it is done, this page is replaced by a fresh one
            self:game_menu(item.entry, function() UIManager:close(screen); self:open_library(up) end)
        end,
        -- the tags to choose from, behind the funnel (the Elipsa)
        filter_menu = large and self:filter_menu(function() refresh() end) or nil,
        on_delete_selected = function(chosen)
            local entries = {}
            for _, item in ipairs(chosen) do entries[#entries + 1] = item.entry end
            self.grid_page = screen.page
            self:confirm_delete_many(entries, function() UIManager:close(screen); self:open_library(up) end)
        end,
        empty_text = #items == 0 and EMPTY or nil,
        title = title_for(#items),
        items = items, cols = 3, rows = 3, compact = true, page = math.max(1, self.grid_page or 1),
        buttons = buttons,
        on_select = function(item)
            self.grid_page = screen.page
            if delete then return self:confirm_delete(item.entry, up) end
            Env.safe("open game", function() self:open_game(item.entry, function() self:open_library(up) end) end)
        end,
        on_button = function(id)
            self.grid_page = screen.page
            if id == "search" then self:ask_filter(up)
            elseif id == "delete" then self.delete_mode = not self.delete_mode; self:open_library(up)
            elseif id == "list" then self:open_list(function() self:open_library(up) end) end
        end,
        on_close = function() self.delete_mode, self.grid_page = false, 1; up() end,
    }
    UIManager:show(screen)
    UIManager:setDirty(nil, "full")
end

-- The board of a saved game at about move 40 (or its last move, if shorter)
function App:thumbnail(entry)
    local text = self:storage():read(entry.path)
    local game = text and SGF.parse(text)
    if not game then return nil end
    local model = ReviewModel.new{ game = game }
    model:last()
    local total = model:state().move_number
    if total > App.GRID_MOVE then model:goto_move(App.GRID_MOVE) end
    local st = model:state()
    return { size = st.size, board = st.board, last = st.last }
end

function App:open_list(up)
    up = up or function() self:go_home() end
    local page, moved = self:load_page(up)
    if not page then return end
    local Menu = require("ui/widget/menu")
    local large_now = require("goreader.app.device_profile").large()
    local items = {}
    for _, e in ipairs(page.items) do
        local words = ""
        if large_now then
            local names = {}
            for _, id in ipairs(e.marks or {}) do names[#names + 1] = self:mark_label(id):lower() end
            words = #names > 0 and (table.concat(names, ", ") .. "   ") or ""
        end
        items[#items + 1] = { text = e.title, mandatory = words .. e.size .. "x" .. e.size
            .. (e.result ~= "" and ("  " .. Library.latin_only(e.result)) or ""), entry = e }
    end
    -- a visible way to delete: the first row switches the list to "tap a game to delete it"
    if self.delete_mode then
        table.insert(items, 1, { text = "Done deleting", mandatory = "", action = "done" })
    else
        table.insert(items, 1, { text = "Delete games…", mandatory = "", action = "delete" })
        if large_now then
            table.insert(items, 1, { text = "View and sort…", mandatory = "", action = "view" })
        end
    end
    -- the Elipsa: a compact list, many rows to a page
    local large = require("goreader.app.device_profile").large()
    local per_page = large and Env.settings():get("library.list_per_page") or Env.settings():get("view.games_per_page")
    local menu
    menu = Menu:new{
        title = (self.delete_mode and "Tap a game to DELETE it" or ((#page.items) .. (large and " KIFU" or " saved games"))) .. (self.filter ~= "" and ("  ·  \"" .. self.filter .. "\"") or "")
            .. (moved > 0 and ("  ·  " .. moved .. " imported") or ""),
        item_table = items, items_per_page = per_page,
        covers_fullscreen = true, is_borderless = true, is_popout = false, title_multilines = false,
        title_bar_left_icon = "appbar.search",
        onLeftButtonTap = function() UIManager:close(menu); self:ask_filter(up) end,
        onMenuSelect = function(_, item)
            UIManager:close(menu)
            if item.action == "view" then return self:view_options(up, true) end
            if item.action then
                self.delete_mode = (item.action == "delete")
                return self:open_list(up)
            end
            if self.delete_mode then return self:confirm_delete(item.entry, up) end
            Env.safe("open game", function() self:open_game(item.entry, function() self:open_list(up) end) end)
        end,
        onMenuHold = function(_, item)
            if not item.entry then return end
            self:game_menu(item.entry, function() UIManager:close(menu); self:open_list(up) end)
        end,
        close_callback = function() UIManager:close(menu); self.delete_mode = false; up() end,
    }
    UIManager:show(menu)
end

-- The order of the saved games, as a name for the pop-up
function App:sort_label()
    local now = Env.settings():get("library.sort")
    local tag = now:match("^tag:(.+)$")
    if tag then return self:mark_label(tag) .. " first" end
    for _, c in ipairs(Library.SORT_CHOICES) do if c[1] == now then return c[2] end end
    return Library.SORT_CHOICES[1][2]
end

-- The pop-up behind the four-squares icon: the order, the games per page, and the list.
-- in_list: shown from the list, which then offers the grid instead. Dismissing it puts the page back.
function App:view_options(up, in_list)
    local function back() if in_list then self:open_list(up) else self:open_library(up) end end
    local per = Env.settings():get("library.per_page")
    local rows = Env.settings():get("library.list_per_page")
    Env.choice_dialog("View and sort", {
        { "sort", "Sort by:  " .. self:sort_label() },
        { "only", "Show only:  " .. (self:selected_labels() ~= "" and self:selected_labels() or "all games") },
        in_list and { "rows", "Rows in the list:  " .. tostring(rows) } or { "per_page", "Games per page:  " .. tostring(per) },
        { "switch", in_list and "Show as pictures" or "Show as a list" },
        { "copies", "Clean up copies" .. ((self._lib and self._lib.copy_groups and #self._lib.copy_groups > 0) and (" (" .. #self._lib.copy_groups .. ")") or "") .. "\226\128\166" },
        { "cancel", "Cancel" },
    }, function(id)
        if id == "sort" then self:choose_sort(back)
        elseif id == "only" then self:choose_only(back)
        elseif id == "copies" then self:cleanup_copies(back)
        elseif id == "per_page" then Env.choose_grid_view("library.per_page", back, App.PER_PAGE_CHOICES)
        elseif id == "rows" then Env.choose_count("library.list_per_page", "Rows in the list", App.LIST_ROW_CHOICES, back)
        elseif id == "switch" then
            -- from the list, `up` is what shows the pictures again
            if in_list then up() else self:open_list(function() self:open_library(up) end) end
        else back() end
    end, back)
end

-- Sort by: the choices of Library.SORT_CHOICES, the one in use marked; `again` puts the page back
function App:choose_sort(again)
    local s = Env.settings()
    local now = s:get("library.sort")
    local choices = {}
    for _, c in ipairs(Library.SORT_CHOICES) do
        choices[#choices + 1] = { c[1], (c[1] == now and "● " or "") .. c[2] }
    end
    choices[#choices + 1] = { "__tag", "A tag first\226\128\166" }
    Env.choice_dialog("Sort saved games by", choices, function(key)
        if key == "__tag" then return self:choose_sort_tag(again) end
        if key and key ~= now then s:set("library.sort", key); s:save(); self.grid_page = 1 end
        again()
    end, again)
end

-- Sort by a tag: the games that have it come first
function App:choose_sort_tag(again)
    local choices = {}
    for _, t in ipairs(self:tags():all()) do choices[#choices + 1] = { "tag:" .. t.id, t.label } end
    Env.choice_dialog("Which tag first?", choices, function(key)
        if key then Env.settings():set("library.sort", key); Env.settings():save(); self.grid_page = 1 end
        again()
    end, again)
end

-- Show only the games that have any of the marks ticked (the same choice as the bar of tags under the page of boards)
function App:choose_only(again)
    local choices = {}
    for _, c in ipairs(self:tag_chips()) do choices[#choices + 1] = { c.id, (c.selected and "\226\156\147  " or "      ") .. c.label } end
    choices[#choices + 1] = { "__all", "Select all" }
    choices[#choices + 1] = { "__none", "Deselect all (show every game)" }
    choices[#choices + 1] = { "__done", "Done" }
    Env.choice_dialog("Show only the games with\xe2\x80\xa6", choices, function(id)
        if not id or id == "__done" then self.grid_page = 1; return again() end
        self.only_marks = self.only_marks or {}
        if id == "__all" then for _, c in ipairs(self:tag_chips()) do self.only_marks[c.id] = true end
        elseif id == "__none" then self.only_marks = {}
        else self.only_marks[id] = (not self.only_marks[id]) or nil end
        self:choose_only(again)
    end, again)
end

-- Copies of the same game (see core/dupes.lua) --------------------------------------------------------------------------

function App:copy_group(entry)
    local lib = self._lib
    return lib and entry.group and lib.copy_groups and lib.copy_groups[entry.group] or nil
end

-- What a copy knows, in a few words
local function knows(e)
    local what = { (e.nmoves or e.moves or 0) .. " moves" }
    if e.analysed then what[#what + 1] = "AI review" end
    if (e.comments or 0) > 0 then what[#what + 1] = e.comments .. " comments" end
    if e.lines then what[#what + 1] = e.line_count .. (e.line_count == 1 and " line" or " lines") .. " played out" end
    return table.concat(what, ", ")
end

--[[ Put the copies of one game into one: mode "merge" first brings what the others know (comments, an engine's notes, tried lines,
     variations, tags) into the one kept; "delete" only deletes the others. Returns how many files were deleted, or nil and why. ]]
function App:merge_copies(group, keeper, mode)
    local storage, tags = self:storage(), self:tags()
    local others = {}
    for _, e in ipairs(group) do if e ~= keeper then others[#others + 1] = e end end
    if mode == "merge" then
        local text, err = storage:read(keeper.path)
        if not text then return nil, "cannot read " .. keeper.file .. " (" .. tostring(err) .. ")" end
        for _, e in ipairs(others) do
            local other = storage:read(e.path)
            if other then
                local merged, why = SGFMerge.games(text, other)
                if not merged then return nil, tostring(why) end
                text = merged
            end
        end
        local ok, werr = storage:write(keeper.path, text)
        if not ok then return nil, "cannot write " .. keeper.file .. " (" .. tostring(werr) .. ")" end   -- nothing is deleted if the merge was not kept
        for _, e in ipairs(others) do                                                         -- the tags go with it
            for _, id in ipairs(tags:get(e.file)) do tags:set(keeper.file, id, true) end
        end
    end
    local deleted = 0
    for _, e in ipairs(others) do
        local ok = storage:delete_game(e.path)
        if ok then deleted = deleted + 1; tags:forget(e.file) end
    end
    return deleted
end

-- Press and hold > Copies: the copies of this game, the one to keep marked; merge them into it, or delete the others.
function App:copies_menu(entry, reopen, keeper)
    local group = self:copy_group(entry)
    if not group then return reopen() end
    keeper = keeper or Dupes.keeper(group)
    local lines = {}
    for _, e in ipairs(group) do
        lines[#lines + 1] = (e == keeper and "\226\134\146 keep:  " or "         ") .. e.file .. "   (" .. knows(e) .. ")"
    end
    local function ask(mode)
        local ConfirmBox = require("ui/widget/confirmbox")
        UIManager:show(ConfirmBox:new{
            text = (mode == "merge" and "Merge " or "Delete ") .. (#group - 1) .. (#group == 2 and " other copy" or " other copies")
                .. (mode == "merge" and (" into \"" .. keeper.file .. "\" and delete them?") or (" and keep \"" .. keeper.file .. "\"?"))
                .. "\nThis cannot be undone.",
            ok_text = mode == "merge" and "Merge" or "Delete",
            cancel_callback = function() self:copies_menu(entry, reopen, keeper) end,
            ok_callback = function()
                local n, err = self:merge_copies(group, keeper, mode)
                Env.info(n and ((mode == "merge" and "Merged. " or "") .. n .. (n == 1 and " copy" or " copies") .. " deleted.")
                    or ("Not done: " .. tostring(err)), 3)
                reopen()
            end,
        })
    end
    Env.choice_dialog("Copies of " .. entry.title .. " (" .. #group .. ")\n\n" .. table.concat(lines, "\n"), {
        { "merge", "Merge into the one to keep" },
        { "delete", "Delete the others" },
        { "choose", "Choose another one to keep\226\128\166" },
        { "cancel", "Cancel" },
    }, function(id)
        if id == "merge" or id == "delete" then ask(id)
        elseif id == "choose" then
            local choices = {}
            for i, e in ipairs(group) do choices[#choices + 1] = { i, (e == keeper and "\226\156\147  " or "      ") .. e.file .. "  (" .. knows(e) .. ")" } end
            Env.choice_dialog("Keep which one?", choices, function(i)
                self:copies_menu(entry, reopen, group[i] or keeper)
            end, function() self:copies_menu(entry, reopen, keeper) end)
        else reopen() end
    end, reopen)
end

-- View > Clean up copies: every game that is saved more than once, in one go
function App:cleanup_copies(back)
    local lib = self._lib
    local groups = lib and lib.copy_groups or {}
    if #groups == 0 then Env.info("No game is saved more than once.", 3); return back() end
    local extra = 0
    for _, g in ipairs(groups) do extra = extra + #g - 1 end
    local function run(mode)
        local ConfirmBox = require("ui/widget/confirmbox")
        UIManager:show(ConfirmBox:new{
            text = (mode == "merge" and "Merge the copies of " or "Delete the extra copies of ") .. #groups .. (#groups == 1 and " game" or " games")
                .. " into the best of each, and delete " .. extra .. " extra " .. (extra == 1 and "file" or "files") .. "?\nThis cannot be undone.",
            ok_text = mode == "merge" and "Merge" or "Delete",
            cancel_callback = function() self:cleanup_copies(back) end,
            ok_callback = function()
                local done, failed = 0, 0
                for _, g in ipairs(groups) do
                    local n = self:merge_copies(g, Dupes.keeper(g), mode)
                    if n then done = done + n else failed = failed + 1 end
                end
                Env.info(done .. " extra " .. (done == 1 and "file" or "files") .. " deleted" .. (failed > 0 and (", " .. failed .. " games not done") or "") .. ".", 3)
                back()
            end,
        })
    end
    Env.choice_dialog(#groups .. (#groups == 1 and " game is" or " games are") .. " saved more than once (" .. extra .. " extra files)", {
        { "merge", "Merge copies into the best of each" },
        { "delete", "Keep only the best of each" },
        { "cancel", "Cancel" },
    }, function(id) if id == "merge" or id == "delete" then run(id) else back() end end, back)
end

function App:confirm_delete(entry, up, reopen)
    local ConfirmBox = require("ui/widget/confirmbox")
    local function again() if reopen then reopen() else self:open_library(up) end end
    UIManager:show(ConfirmBox:new{
        text = "Delete \"" .. entry.title .. "\"?\nThe file is removed from the Kobo.",
        ok_text = "Delete",
        cancel_callback = again,
        ok_callback = function()
            local ok, err = self:storage():delete_game(entry.path)
            if ok then self:tags():forget(entry.file) end
            Env.info(ok and "Deleted." or ("Could not delete: " .. tostring(err)), 2)
            again()
        end,
    })
end

-- The games ticked on the page of boards: one question for all of them. Cancel leaves them ticked; `done` follows a delete.
function App:confirm_delete_many(entries, done)
    if #entries == 0 then return end
    local ConfirmBox = require("ui/widget/confirmbox")
    local names = {}
    for i = 1, math.min(#entries, 6) do names[#names + 1] = entries[i].title end
    if #entries > 6 then names[#names + 1] = "\226\128\166 and " .. (#entries - 6) .. " more" end
    UIManager:show(ConfirmBox:new{
        text = (#entries == 1 and "Delete this game?" or ("Delete these " .. #entries .. " games?")) .. "\n\n" .. table.concat(names, "\n")
            .. "\n\n" .. (#entries == 1 and "The file is" or "The files are") .. " removed from the Kobo. This cannot be undone.",
        ok_text = "Delete",
        ok_callback = function()
            local deleted, failed = 0, 0
            for _, e in ipairs(entries) do
                if self:storage():delete_game(e.path) then deleted = deleted + 1; self:tags():forget(e.file)
                else failed = failed + 1 end
            end
            Env.info(deleted .. (deleted == 1 and " game" or " games") .. " deleted."
                .. (failed > 0 and (" " .. failed .. " could not be deleted.") or ""), 2)
            done()
        end,
    })
end

function App:ask_filter(up)
    up = up or function() self:go_home() end
    local InputDialog = require("ui/widget/inputdialog")
    local dlg
    dlg = InputDialog:new{
        title = "Search saved games (name, player, event)", input = self.filter, input_type = "text",
        buttons = {{
            { text = "Show all", callback = function() UIManager:close(dlg); self.filter = ""; self:open_library(up) end },
            { text = "Search", is_enter_default = true, callback = function()
                self.filter = dlg:getInputText() or ""; UIManager:close(dlg); self:open_library(up) end },
        }},
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

-- The boxes for the tags of one game: the tags that can be chosen, each ticked when the game has it. (AI review is also on when an
-- engine has looked at the game, which a tag cannot undo.)
function App:tags_of(entry)
    local out = {}
    for _, t in ipairs(self:tags():all()) do
        out[#out + 1] = { id = t.id, label = t.label, mark = t.id, selected = Library.has_mark(entry, t.id) }
    end
    return out
end

-- Press and hold on a game: its board, everything about it, its marks, the boxes for its tags (a tap turns one on or off) and what
-- can be done with it. `reopen` shows the page of games again.
function App:game_menu(entry, reopen)
    local GameDetails = require("goreader.ui.gamedetails")
    local tags = self:tags()
    local win
    local function state()
        return { tags = self:tags_of(entry), marks = entry.marks, lines = Library.details(entry, tags) }
    end
    local function changed()                                    -- the game's tags were changed: its marks and the window follow
        entry.tags = tags:get(entry.file)
        entry.marks = Library.marks(entry, tags)
        win:set(state())
    end
    local initial = state()
    win = GameDetails:new{
        title = entry.title,
        lines = initial.lines, marks = initial.marks, tags = initial.tags,
        board = function() return self:thumbnail(entry) end,
        buttons = entry.copies and { { "copies", "Copies (" .. entry.copies .. ")\226\128\166" }, { "open", "Open" }, { "delete", "Delete" }, { "close", "Close" } }
            or { { "open", "Open" }, { "delete", "Delete" }, { "close", "Close" } },
        on_toggle = function(id)
            local ok, err
            if id == "ai-review" then
                -- on by itself when an engine has looked at the game; the reader can still switch it off (and on again)
                local on = Library.has_mark(entry, "ai-review")
                local NO_AI = require("goreader.services.gametags").NO_AI
                ok, err = tags:set(entry.file, "ai-review", (not on) and not entry.analysed)
                if ok then ok, err = tags:set(entry.file, NO_AI, on and entry.analysed or false) end
            else
                ok, err = tags:toggle(entry.file, id)
            end
            if not ok then Env.info("The tag could not be kept (" .. tostring(err) .. ")", 3); return end
            changed()
        end,
        on_add = function()
            Env.text_dialog("New tag", "", "Add", function(text)
                if text and text:match("%S") then
                    local made, why = tags:add_custom(text)
                    if made then tags:set(entry.file, made, true); changed()
                    else Env.info("Not added: " .. tostring(why), 3) end
                end
            end, false)
        end,
        on_action = function(id)
            if id == "copies" then self:copies_menu(entry, reopen)
            elseif id == "open" then Env.safe("open game", function() self:open_game(entry, reopen) end)
            elseif id == "delete" then self:confirm_delete(entry, nil, reopen)
            else reopen() end
        end,
        on_close = reopen,
    }
    UIManager:show(win)
end

function App:open_game(entry, back)
    back = back or function() self:go_home() end
    local text, err = self:storage():read(entry.path)
    if not text then Env.info("Could not read the file: " .. tostring(err)); return back() end
    local game = SGF.parse(text)
    if not game then Env.info("This file is not a readable SGF game."); return back() end
    local model = ReviewModel.new{ game = game }
    model:go_to_start_position()                  -- latest move, or move 40 for a finished game
    local large = require("goreader.app.device_profile").large()
    -- an analysed game gets its own screen on the Elipsa: errors, score and a graph of the game
    -- (an analysed game used to have a screen of its own; on the Elipsa the analysis is now the third panel of the one screen, after
    -- the tree and the commentary)
    local Kind = Controller
    local ctl = Kind.new{
        model = model, title = entry.title,
        edit_note = function(initial, cb)
            Env.text_dialog("Note for move " .. model:state().move_number, initial, "Save note", cb, true)
        end,
        save = function(sgf_text) return self:storage():write(entry.path, sgf_text) end,
        more_menu = function(choices, cb) Env.choice_dialog("More", choices, cb) end,
        back_button = large,
        play_out = large,                            -- the Elipsa only: the Forma's screens are frozen
        choose_mark = function(current, cb)
            local choices = {}
            for _, j in ipairs(ReviewModel.JUDGEMENTS) do
                choices[#choices + 1] = { j.id, j.symbol .. "  " .. j.name .. (current == j.id and "  (now)" or "") }
            end
            choices[#choices + 1] = { "none", "No mark" }
            Env.choice_dialog("Mark this move", choices, cb)
        end,
        ask_branch_name = function(initial, cb) Env.text_dialog("Name this branch", initial, "Save", cb, false) end,
        show_tree = function(tree_model, done)
            local TreeView = require("goreader.ui.treeview")
            UIManager:show(TreeView:new{ model = tree_model, main_button = large, on_close = done })
        end,
    }
    local screen
    ctl.on_change = function() if screen then screen:update() end end
    -- the Elipsa: an analysed game has its own screen; any other opens on the newer one (tree or commentary, one row of buttons)
    local View = (large and require("goreader.ui.reviewscreen")) or GameScreen
    screen = View:new{ controller = ctl, on_close = function() back() end,
                       choose = function(title, choices, cb) Env.choice_dialog(title, choices, cb) end,
                       show_text = function(title, text) Env.show_text(title, text) end }
    UIManager:show(screen)
    UIManager:setDirty(nil, "full")
end

function App:menu_items()
    return { text = require("goreader.app.device_profile").large() and "KIFU" or "Saved games", callback = function() Env.safe("saved games", function() self:open_library() end) end }
end

return App

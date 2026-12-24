--[[
    goreader/ui/tryoutscreen.lua - trying moves before choosing one (the Elipsa 2E).

    From the top: the icon strip, one line saying where you are, the board, the
    tree of everything tried, and ONE row of buttons:

        <   >   !?   delete    CHOOSE:  A  B  C ...    more

    A tap on the tall bar at the left of the tree, which every line starts from, goes back to
    the position of the real game; nothing is lost by it. Two fingers drag the tree about;
    pinching zooms it.
    CHOOSE: is only a word. The letters after it are the lines tried so far (A, B ... as they
    appear in the tree); a tap on one takes that line's first move back to the game, where it
    still has to be confirmed: nothing is ever sent from here. When the game is waiting for the
    opponent (`waiting = name`) there is nothing to choose: the same screen is for thinking ahead.

        UIManager:show(TryoutScreen:new{ tryout = Tryout, title = "...",
            on_choose = function(move) end,          -- { col, row, color } | { pass = true }
            on_close = function() end,
            edit_note = function(initial, cb) end, ask_name = function(default, cb) end,
            save_new = function(name, sgf) -> true, path | nil, err end,
            choose = function(title, choices, cb) end,
            autosave = function(sgf) -> true | nil, err })   -- (optional) called whenever the lines change
--]]

local InputContainer = require("ui/widget/container/inputcontainer")
local GestureRange   = require("ui/gesturerange")
local UIManager      = require("ui/uimanager")
local Geom           = require("ui/geometry")
local Screen         = require("device").screen
local Kit            = require("goreader.ui.kit")
local BoardView      = require("goreader.ui.boardview")
local Topbar         = require("goreader.ui.topbar")
local TreeLayout     = require("goreader.ui.treelayout")
local Model          = require("goreader.ui.gamemodel")
local TreeGestures   = require("goreader.ui.treegestures")

local View = InputContainer:extend{ name = "goreader_tryoutscreen", tryout = nil, title = nil }

local REASONS = {
    occupied = "That point is taken.", suicide = "Not allowed: no liberties.",
    ko = "Not allowed: ko.", superko = "Not allowed: repeats a position.",
}
local function colour_name(c) return c == "W" and "White" or "Black" end

-- ---------------------------------------------------------------------------
-- Layout (pure)
-- ---------------------------------------------------------------------------

local TREE_ROWS = 4
local BAR_CELLS = 2.4                          -- the start bar: this many cells wide, as tall as the tree

local clamp = Kit.clamp

function View.layout(sw, sh, mm)
    local pad = mm(1.5)
    local L = { pad = pad }
    local y = 0
    L.strip = { y = y, h = Topbar.height(mm) }; y = y + L.strip.h
    L.status = { y = y, h = mm(8) }; y = y + L.status.h
    local row_h = mm(13)
    L.buttons = { x = pad, y = sh - row_h - pad, w = sw - 2 * pad, h = row_h }
    local cell = mm(8.4)
    local board = math.min(sw - 2 * pad, L.buttons.y - y - TREE_ROWS * cell - mm(2))
    L.board = { x = math.floor((sw - board) / 2), y = y, size = board }; y = y + board + mm(1)
    L.tree = { x = pad, y = y, w = sw - 2 * pad, h = L.buttons.y - y - mm(1), cell = cell }
    return L
end

-- ---------------------------------------------------------------------------
-- Widget
-- ---------------------------------------------------------------------------

function View:init()
    self.sw, self.sh = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.sw, h = self.sh }
    -- two fingers on the tree: drag it about, pinch to zoom
    local T = View.layout(self.sw, self.sh, Kit.mm).tree
    local on_tree = Geom:new{ x = T.x, y = T.y, w = T.w, h = T.h }
    self.ges_events = TreeGestures.events(on_tree)
    self.ges_events.Tap = { GestureRange:new{ ges = "tap", range = self.dimen } }
    self.key_events = { Close = { { "Back" } } }
    self.zoom, self.manual = 1, false
    self.edit_note = self.edit_note or function() end
    self.ask_name = self.ask_name or function() end
    self.choose = self.choose or function() end
    self.r0, self.c0, self.message = 0, 0, nil
    self.rects, self.nodes = {}, {}
    self:_autosave()
end

-- With auto-save on: write the lines whenever they have changed (nothing is written before there is a line)
function View:_autosave()
    local t = self.tryout
    if not self.autosave or (#t.start.children == 0 and not self.saved_text) then return end
    local text = t.model:to_sgf()
    if text == self.saved_text then return end
    local ok, err = self.autosave(text)
    if ok then self.saved_text = text
    else self.message = "Auto-save failed: " .. tostring(err) end
end

function View:getSize() return self.dimen end

function View:status_text(state)
    local t = self.tryout
    local turn = colour_name(state.to_move)
    if self.message then return self.message end
    if t:at_start() then
        local n = #t:lines()
        if self.waiting then
            if n == 0 then return "Waiting for " .. self.waiting .. " (" .. turn .. "). Try their move, then your answers." end
            return "Waiting for " .. self.waiting .. "  \194\183  " .. n .. (n == 1 and " line" or " lines") .. "  \194\183  tap a new point to add one"
        end
        if n == 0 then return "Your move (" .. turn .. "). Tap a point to try it." end
        return "Your move (" .. turn .. ")  \194\183  " .. n .. (n == 1 and " line" or " lines") .. "  \194\183  tap a letter or a new point"
    end
    local text = "Line " .. (t:letter() or "?") .. "  \194\183  move " .. t:depth() .. " of " .. t:line_length() .. "  \194\183  " .. turn .. " to play"
    local j = Model.judgement_of(t:current())
    if j then text = text .. "  \194\183  " .. j.symbol .. " " .. j.name end
    local root = t:line_root()
    local name = root and root:get("N", "") or ""
    if name ~= "" then text = text .. "  \194\183  " .. name end
    local note = t:current():get("C", "")
    if note ~= "" then text = text .. "  \194\183  " .. note:gsub("%s+", " ") end
    return text
end

-- -- the tree ------------------------------------------------------------------

function View:_paint_tree(bb, x, y, T)
    local t = self.tryout
    local layout = TreeLayout.build({ root = t.start })
    local cell = TreeGestures.cell_for(T.cell, self.zoom)
    local bar_w = math.floor(T.cell * BAR_CELLS)
    local rows = math.max(1, math.floor(T.h / cell))
    local cols = math.max(2, math.floor((T.w - bar_w) / cell))
    local tx, ty = x + T.x, y + T.y
    self.nodes = {}
    Kit.fill(bb, tx, ty - Kit.mm(0.5), T.w, 2, Kit.LIGHT)

    local maxcol = 0
    for _, n in ipairs(layout.nodes) do if n.col > maxcol then maxcol = n.col end end
    local max_c0, max_r0 = math.max(0, maxcol - cols), math.max(0, layout.rows - rows)

    local cur = layout.index[t:current()] or 1
    local here = layout.nodes[cur]
    -- Keep where you are in view, unless the tree has been moved by hand since you last moved; at the start the list stays as
    -- you left it
    if t:current() ~= self._seen then self._seen, self.manual = t:current(), false end
    if not self.manual then
        if not t:at_start() then
            if here.row < self.r0 then self.r0 = here.row end
            if here.row > self.r0 + rows - 1 then self.r0 = here.row - rows + 1 end
            if here.col - self.c0 < 1 then self.c0 = math.max(0, here.col - 1) end
            if here.col - self.c0 > cols - 1 then self.c0 = here.col - cols + 1 end
        else
            self.c0 = 0
        end
    end
    self.c0, self.r0 = clamp(self.c0, 0, max_c0), clamp(self.r0, 0, max_r0)
    self.tg = { base = T.cell, cell = cell, bar_w = bar_w, tx = tx + bar_w, ty = ty, first_col = 1, area_w = T.w - bar_w, area_h = T.h,
                ncols = maxcol, nrows = layout.rows, rows = rows, cols = cols, max_c0 = max_c0, max_r0 = max_r0 }
    self.tree_region = Geom:new{ x = tx, y = ty - Kit.mm(1), w = T.w, h = T.h + Kit.mm(1) }

    -- a node's centre; columns count moves from the start, the first one just right of the bar
    local function cx(col) return tx + bar_w + math.floor((col - self.c0 - 0.5) * cell) end
    local function cy(row) return ty + math.floor((row - self.r0) * cell + cell / 2) end
    local function shown_row(row) return row >= self.r0 and row <= self.r0 + rows - 1 end
    local function shown_col(col) return col - self.c0 >= 1 and col - self.c0 <= cols end
    local lw = math.max(3, Kit.mm(0.4))

    -- the start: a tall bar the whole height of the tree, which every line comes out of; a tap on it goes back to the game
    local bar = { x = tx, y = ty, w = bar_w, h = T.h }
    self.tree_bar = bar
    Kit.fill(bb, bar.x, bar.y, bar.w, bar.h, Kit.BLACK)
    if t:at_start() then Kit.border(bb, bar.x + 5, bar.y + 5, bar.w - 10, bar.h - 10, 3, Kit.WHITE) end
    local px = Kit.mm(3.6)
    Kit.text_centered(bb, bar.x + bar.w / 2, bar.y + bar.h / 2 - px * 0.75, "MY", px, Kit.WHITE, true)
    Kit.text_centered(bb, bar.x + bar.w / 2, bar.y + bar.h / 2 + px * 0.75, "MOVE", px, Kit.WHITE, true)

    -- lines first: along from the bar or from the move before, down from a fork
    for _, n in ipairs(layout.nodes) do
        local p = n.parent and layout.nodes[n.parent]
        if p then
            if p.col == 0 then
                if shown_row(n.row) and shown_col(n.col) then
                    Kit.fill(bb, tx + bar_w, cy(n.row) - lw / 2, cx(n.col) - (tx + bar_w), lw, Kit.BLACK)
                end
            else
                local parent_shown = shown_col(p.col)
                if parent_shown and n.row > p.row then
                    local top_row, bottom_row = math.max(p.row, self.r0), math.min(n.row, self.r0 + rows - 1)
                    if bottom_row >= top_row then
                        Kit.fill(bb, cx(p.col) - lw / 2, cy(top_row), lw, cy(bottom_row) - cy(top_row), Kit.BLACK)
                    end
                end
                if shown_row(n.row) and shown_col(n.col) then
                    local from = parent_shown and cx(p.col) or (tx + bar_w)           -- the parent scrolled off to the left
                    Kit.fill(bb, from, cy(n.row) - lw / 2, cx(n.col) - from, lw, Kit.BLACK)
                end
            end
        end
    end

    local r = math.floor(cell * 0.38)
    local ring = math.max(3, math.floor(cell * 0.1))
    local edge = math.max(2, math.floor(r * 0.12))
    for i, n in ipairs(layout.nodes) do
        if n.node ~= t.start and shown_row(n.row) and shown_col(n.col) then
            local nx, ny = cx(n.col), cy(n.row)
            if i == cur then bb:paintCircle(nx, ny, r + ring, Kit.BLACK); bb:paintCircle(nx, ny, r + math.floor(ring / 3), Kit.WHITE) end
            bb:paintCircle(nx, ny, r, Kit.BLACK)                    -- the tree is plain black and white
            if n.color == "W" then bb:paintCircle(nx, ny, r - edge, Kit.WHITE) end
            local ink = n.color == "B" and Kit.WHITE or Kit.BLACK
            local letter = (n.node.parent == t.start) and self.tryout.letter_of(n.node)
            local label = letter or tostring(n.col)
            Kit.text_centered(bb, nx, ny, label, math.floor(r * (letter and 1.2 or #label > 2 and 0.8 or 0.95)), ink, true)
            local j = Model.judgement_of(n.node)
            if j then
                local bx, by, br = nx + math.floor(r * 0.9), ny - math.floor(r * 0.7), math.floor(r * 0.55)
                bb:paintCircle(bx, by, br, Kit.BLACK); bb:paintCircle(bx, by, br - edge, Kit.WHITE)
                Kit.text_centered(bb, bx, by, j.symbol, math.floor(br * 1.3), Kit.BLACK, true)
            end
            self.nodes[#self.nodes + 1] = { x = nx - cell / 2, y = ny - cell / 2, w = cell, h = cell, node = n.node }
        end
    end

    -- more lines than room: say so, and let a tap move the window
    self.more_up, self.more_down = nil, nil
    local function pager(label, py)
        local pxs = Kit.mm(3.4)
        local w = Kit.text_width(bb, label, pxs, true) + Kit.mm(5)
        local rx = tx + T.w - w
        Kit.fill(bb, rx, py, w, Kit.mm(6), Kit.WHITE); Kit.border(bb, rx, py, w, Kit.mm(6), 2, Kit.BLACK)
        Kit.text_centered(bb, rx + w / 2, py + Kit.mm(3), label, pxs, Kit.BLACK, true)
        return { x = rx - Kit.mm(2), y = py - Kit.mm(1), w = w + Kit.mm(2), h = Kit.mm(8) }
    end
    if self.r0 > 0 then self.more_up = pager(self.r0 .. " more above", ty) end
    local below = layout.rows - self.r0 - rows
    if below > 0 then self.more_down = pager(below .. " more below", ty + T.h - Kit.mm(6)) end

    if #t.start.children == 0 then
        Kit.text_left(bb, tx + bar_w + Kit.mm(2), cy(0), "Each first move you try becomes a line: A, B, C\226\128\166", Kit.mm(3.8), Kit.DARK)
    end
end

-- -- the buttons ---------------------------------------------------------------

-- The row, left to right: the icon buttons, the word CHOOSE: and a box for each line tried (A, B ...), then "more". Widths are
-- in millimetres so that every box is big enough to hit.
local ICON_MM, BOX_MM, MORE_MM, GAP_MM = 13, 11.5, 13, 1.2
local PASS_MM, X_MM = 16, 13                 -- Pass and the X (leave) at the right-hand end, X in the corner

-- Is there anything for "more" to offer besides Pass (which has a button of its own)?
function View:has_more()
    local t = self.tryout
    return (not t:at_start()) or self.zoom ~= 1 or self.manual or #t.start.children > 0
end

function View:button_items(bb)
    local t = self.tryout
    local away = not t:at_start()
    local items = {
        { id = "prev", glyph = "chevron_left", mm = ICON_MM, enabled = away },
        { id = "next", glyph = "chevron_right", mm = ICON_MM, enabled = #t:current().children > 0 },
        { id = "mark", label = "! ?", mm = ICON_MM, enabled = away },
        { id = "delete", glyph = "trash", mm = ICON_MM, enabled = away },
    }
    local px = Kit.mm(3.9)
    local word = self.waiting and "THINKING AHEAD" or "CHOOSE:"
    local word_w = (bb and Kit.text_width(bb, word, px, true) or Kit.mm(25)) + Kit.mm(5)
    items[#items + 1] = { text = word, w = word_w }
    if not self.waiting then
        local lines = t:lines()
        local gap = Kit.mm(GAP_MM)
        local used = word_w + gap
        for _, it in ipairs(items) do used = used + (it.w or Kit.mm(it.mm)) + gap end
        local right = Kit.mm(PASS_MM) + Kit.mm(X_MM) + 2 * gap + (self:has_more() and (Kit.mm(MORE_MM) + gap) or 0)
        local room = self.sw - 2 * Kit.mm(1.5) - used - right
        local fit = math.max(0, math.floor((room + gap) / (Kit.mm(BOX_MM) + gap)))
        local shown = #lines <= fit and #lines or math.max(0, fit - 1)
        local here = t:letter()
        for i = 1, shown do
            local l = lines[i]
            items[#items + 1] = { id = "choose:" .. l.letter, label = l.letter, mm = BOX_MM, enabled = true, primary = (l.letter == here) }
        end
        if shown < #lines then items[#items + 1] = { id = "choose_more", label = "\226\128\166", mm = BOX_MM, enabled = true } end
    end
    -- the right-hand end, from the corner: the X (leave), Pass, and "more" when it has anything besides Pass
    if self:has_more() then items[#items + 1] = { id = "more", glyph = "more", mm = MORE_MM, enabled = true, right = true } end
    items[#items + 1] = { id = "pass", label = "Pass", mm = PASS_MM, enabled = true, right = true }
    items[#items + 1] = { id = "cancel", glyph = "close", mm = X_MM, enabled = true, right = true }
    return items
end

function View:_paint_buttons(bb, x, y, B)
    local items = self:button_items(bb)
    local gap = Kit.mm(GAP_MM)
    local bx = x + B.x
    local right_edge = x + B.x + B.w
    local right_x = {}                                               -- the items at the right-hand end, placed from the corner inwards
    do
        local edge = right_edge
        for i = #items, 1, -1 do
            local it = items[i]
            if it.right then
                local w = it.w or math.floor(Kit.mm(it.mm))
                edge = edge - w
                right_x[it] = edge
                edge = edge - gap
            end
        end
    end
    for _, it in ipairs(items) do
        local w = it.w or math.floor(Kit.mm(it.mm))
        local by, h = y + B.y, B.h
        if it.right then bx = right_x[it] end
        if it.text then                                              -- a word, not a button
            Kit.text_left(bb, bx + Kit.mm(1), by + h / 2, it.text, Kit.mm(3.9), Kit.BLACK, true)
        else
            local ink = it.enabled and (it.primary and Kit.WHITE or Kit.BLACK) or Kit.MID
            Kit.fill(bb, bx, by, w, h, it.primary and Kit.BLACK or Kit.WHITE)
            Kit.border(bb, bx, by, w, h, 3, it.enabled and Kit.BLACK or Kit.LIGHT)
            local g = math.floor(h * 0.56)
            if it.glyph then
                Topbar.glyph(bb, it.glyph, bx + math.floor((w - g) / 2), by + math.floor((h - g) / 2), g, ink)
            else
                Kit.text_centered(bb, bx + w / 2, by + h / 2, it.label, Kit.mm((it.id:find("^choose") and 6) or (it.id == "pass" and 4.4) or 5), ink, true)
            end
            self.rects[#self.rects + 1] = { id = it.id, x = bx, y = by, w = w, h = h, enabled = it.enabled }
        end
        if not it.right then bx = bx + w + gap end
    end
end

function View:paintTo(bb, x, y)
    local L = View.layout(self.sw, self.sh, Kit.mm)
    self.lay, self.rects = L, {}
    Kit.fill(bb, x, y, self.sw, self.sh, Kit.WHITE)
    local board, state = self.tryout:board_state()
    local icons = { { label = "move " .. (self.tryout.start:move_number() + 1) } }
    for _, it in ipairs(Topbar.section_icons(self) or {}) do icons[#icons + 1] = it end
    for _, r in ipairs(Topbar.paint(bb, x, y, self.sw, { title = self.title or "Try moves", back = true, home = true, goto_menu = true,
            icons = icons })) do
        self.rects[#self.rects + 1] = r
    end
    Kit.text_left(bb, x + L.pad, y + L.status.y + L.status.h / 2, self:status_text(state), Kit.mm(4.2), Kit.BLACK, true, self.sw - 2 * L.pad)
    local B = L.board
    self.board_lay = BoardView.layout(B.size, board.size, { coords = BoardView.show_coordinates() })
    BoardView.paint(bb, x + B.x, y + B.y, self.board_lay, board, { show_numbers = true, sprites = true })
    self:_paint_tree(bb, x, y, L.tree)
    self:_paint_buttons(bb, x, y, L.buttons)
end

-- -- input ---------------------------------------------------------------------

function View:update()
    if self.closed then return end
    self:_autosave()
    UIManager:setDirty(self, "ui")
end


-- -- two fingers on the tree: ui/treegestures.lua (shared with the full-screen variation tree)
TreeGestures.install(View)

function View:board_tap(col, row)
    self.message = nil
    local ok, why = self.tryout:play(col, row)
    if not ok then self.message = REASONS[why] or ("Cannot play there (" .. tostring(why) .. ")") end
end

function View:button(id)
    local t = self.tryout
    self.message = nil
    if id == "start" then t:to_start()
    elseif id == "prev" then t:back()
    elseif id == "next" then t:forward()
    elseif id == "mark" then t:cycle_mark()
    elseif id == "delete" then
        if #t:current().children == 0 then t:delete()
        else
            self.choose("Delete this move and all that follows it?", { { "delete", "Delete" }, { "keep", "Keep" } }, function(c)
                if c == "delete" then t:delete(); self:update() end
            end)
        end
    elseif id == "choose" then
        self:_choose(t:first_move())
    elseif id:find("^choose:") then
        local letter = id:sub(8)
        for _, l in ipairs(t:lines()) do
            if l.letter == letter then self:_choose(l.pass and { pass = true } or { col = l.col, row = l.row, color = l.color }) end
        end
    elseif id == "choose_more" then
        local choices = {}
        for _, l in ipairs(t:lines()) do choices[#choices + 1] = { "choose:" .. l.letter, "Line " .. l.letter } end
        self.choose("Choose which line?", choices, function(c) if c then self:button(c); self:update() end end)
    elseif id == "pass" then t:pass()
    elseif id == "cancel" then self:close()
    elseif id == "more" then self:more()
    end
end

-- Take a line's first move back to the game (to be confirmed there). Not when the game is waiting for the opponent.
function View:_choose(move)
    if not move or self.waiting then return end
    self:close()
    if self.on_choose then self.on_choose(move) end
end

function View:more()
    local t = self.tryout
    local choices = {}                                                      -- Pass has a button of its own
    if not t:at_start() then
        choices[#choices + 1] = { "note", "Note on this move" }
        choices[#choices + 1] = { "name", "Name this line" }
    end
    if self.zoom ~= 1 or self.manual then choices[#choices + 1] = { "fit", "Reset the tree view" } end
    if #t.start.children > 0 then
        choices[#choices + 1] = { "save", "Save as an SGF\226\128\166" }
        choices[#choices + 1] = { "clear", "Delete all lines" }
    end
    choices[#choices + 1] = { "close", "Close" }                          -- a way out that is plainly there
    self.choose("More", choices, function(id) if id and id ~= "close" then self:more_choice(id); self:update() end end)
end

function View:more_choice(id)
    local t = self.tryout
    if id == "pass" then t:pass()
    elseif id == "fit" then self.zoom, self.manual, self.c0, self.r0 = 1, false, 0, 0
    elseif id == "note" then
        self.edit_note(t:current():get("C", ""), function(text)
            if text ~= nil then t.model:set_comment(text); self:update() end
        end)
    elseif id == "name" then
        local root = t:line_root()
        self.ask_name(root:get("N", ""), function(text)
            if text ~= nil then root.props["N"] = (text:match("%S") and { text } or nil); self:update() end
        end)
    elseif id == "save" then
        self.ask_name((self.title or "Try moves"):gsub("^Try moves%s*\194\183%s*", "") .. " lines", function(name)
            if not name or not name:match("%S") or not self.save_new then return end
            local ok, err = self.save_new(name, t.model:to_sgf())
            self.message = ok and ("Saved as: " .. name) or ("Could not save: " .. tostring(err))
            self:update()
        end)
    elseif id == "clear" then
        self.choose("Delete every line tried?", { { "delete", "Delete all" }, { "keep", "Keep" } }, function(c)
            if c == "delete" then t:clear(); self.r0, self.c0 = 0, 0; self:update() end
        end)
    end
end

function View:onTap(_, ges)
    local p, L = ges.pos, self.lay
    if not L then return true end
    if Kit.inside(self.tree_bar, p.x, p.y) then                              -- the tall bar at the left of the tree: back to the game
        self.message = nil
        self.tryout:to_start(); self.manual = false
        self:update()
        return true
    end
    for _, r in ipairs(self.rects) do
        if Kit.inside(r, p.x, p.y) then
            if r.enabled == false then return true end
            if r.id == "back" then return self:close() end
            if r.id == "home" then local home = self.home_action or Topbar.hooks.home; if home then Topbar.leave(self, home) end; return true end
            if r.id == "goto" then Topbar.goto_menu(function(fn) Topbar.leave(self, fn) end, self.section); return true end
            if r.id == "wifi" then Topbar.tap_wifi(self); return true end
            self:button(r.id)
            self:update()
            return true
        end
    end
    if Kit.inside(self.more_up, p.x, p.y) then self.r0 = math.max(0, self.r0 - TREE_ROWS + 1); self.tryout:to_start(); self:update(); return true end
    if Kit.inside(self.more_down, p.x, p.y) then self.r0 = self.r0 + TREE_ROWS - 1; self.tryout:to_start(); self:update(); return true end
    for _, n in ipairs(self.nodes) do
        if Kit.inside(n, p.x, p.y) then
            self.message = nil
            self.tryout:goto_node(n.node)
            self:update()
            return true
        end
    end
    local B = L.board
    if p.x >= B.x and p.x < B.x + B.size and p.y >= B.y and p.y < B.y + B.size then
        local col, row = BoardView.point_at(self.board_lay, p.x - B.x, p.y - B.y)
        if col then self:board_tap(col, row); self:update() end
    end
    return true
end

function View:onClose() return self:close() end

function View:close()
    if self.closed then return true end
    self:_autosave()
    self.closed = true
    UIManager:close(self)
    UIManager:setDirty("all", "full")
    if self.on_close then Kit.safe(self.on_close) end
    return true
end

Topbar.network_handlers(View)

return View

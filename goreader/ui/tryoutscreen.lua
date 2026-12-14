--[[
    goreader/ui/tryoutscreen.lua - trying moves before choosing one (the Elipsa 2E).

    From the top: the icon strip, one line saying where you are, the board, the
    tree of everything tried, and ONE row of buttons:

        MY MOVE   <   >   !?   delete   CHOOSE A   more

    MY MOVE goes back to the position of the real game; nothing is lost by it.
    CHOOSE A takes that line's first move back to the game, where it still has to
    be confirmed: nothing is ever sent from here.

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
    self.ges_events = { Tap = { GestureRange:new{ ges = "tap", range = self.dimen } } }
    self.key_events = { Close = { { "Back" } } }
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
    local cell = T.cell
    local rows = math.max(1, math.floor(T.h / cell))
    local cols = math.max(3, math.floor(T.w / cell))
    local tx, ty = x + T.x, y + T.y
    self.nodes = {}
    Kit.fill(bb, tx, ty - Kit.mm(0.5), T.w, 2, Kit.LIGHT)

    local cur = layout.index[t:current()] or 1
    local here = layout.nodes[cur]
    -- keep where you are in view; at the start the list stays as you left it
    if not t:at_start() then
        if here.row < self.r0 then self.r0 = here.row end
        if here.row > self.r0 + rows - 1 then self.r0 = here.row - rows + 1 end
        if here.col - self.c0 < 1 then self.c0 = math.max(0, here.col - 1) end
        if here.col - self.c0 > cols - 2 then self.c0 = here.col - cols + 2 end
    else
        self.c0 = 0
    end
    self.r0 = math.max(0, math.min(self.r0, math.max(0, layout.rows - rows)))

    local function cx(col) return tx + math.floor((col == 0 and 0 or col - self.c0) * cell + cell / 2) end
    local function cy(row) return ty + math.floor((row - self.r0) * cell + cell / 2) end
    local function shown_row(row) return row >= self.r0 and row <= self.r0 + rows - 1 end
    local function shown_col(col) return col == 0 or (col - self.c0 >= 1 and col - self.c0 <= cols - 1) end
    local lw = math.max(3, Kit.mm(0.4))

    -- lines first: down from the move before, then across
    for _, n in ipairs(layout.nodes) do
        local p = n.parent and layout.nodes[n.parent]
        if p and shown_col(p.col) then
            local top_row = math.max(p.row, self.r0)
            local bottom_row = math.min(n.row, self.r0 + rows - 1)
            if n.row > p.row and bottom_row >= top_row then
                Kit.fill(bb, cx(p.col) - lw / 2, cy(top_row), lw, cy(bottom_row) - cy(top_row), Kit.BLACK)
            end
            if shown_row(n.row) and shown_col(n.col) then
                Kit.fill(bb, cx(p.col), cy(n.row) - lw / 2, cx(n.col) - cx(p.col), lw, Kit.BLACK)
            end
        end
    end

    local r = math.floor(cell * 0.38)
    local root_row_shown = math.max(self.r0, 0)
    for i, n in ipairs(layout.nodes) do
        local row = (n.node == t.start) and root_row_shown or n.row       -- the start never scrolls away
        if shown_row(row) and shown_col(n.col) then
            local px, py = cx(n.col), cy(row)
            local is_here = i == cur
            if n.node == t.start then
                local s = math.floor(r * 0.95)
                if is_here then Kit.fill(bb, px - s - Kit.mm(0.8), py - s - Kit.mm(0.8), 2 * (s + Kit.mm(0.8)), 2 * (s + Kit.mm(0.8)), Kit.BLACK)
                                Kit.fill(bb, px - s - Kit.mm(0.2), py - s - Kit.mm(0.2), 2 * (s + Kit.mm(0.2)), 2 * (s + Kit.mm(0.2)), Kit.WHITE) end
                Kit.fill(bb, px - s + Kit.mm(0.3), py - s + Kit.mm(0.3), 2 * (s - Kit.mm(0.3)), 2 * (s - Kit.mm(0.3)), Kit.BLACK)
                bb:paintCircle(px, py, math.floor(r * 0.3), Kit.WHITE)
            else
                if is_here then bb:paintCircle(px, py, r + Kit.mm(0.9), Kit.BLACK); bb:paintCircle(px, py, r + Kit.mm(0.3), Kit.WHITE) end
                bb:paintCircle(px, py, r, Kit.BLACK)                    -- the tree is plain black and white
                if n.color == "W" then bb:paintCircle(px, py, r - 3, Kit.WHITE) end
                local ink = n.color == "B" and Kit.WHITE or Kit.BLACK
                local letter = (n.node.parent == t.start) and self.tryout.letter_of(n.node)
                local label = letter or tostring(n.col)
                Kit.text_centered(bb, px, py, label, math.floor(r * (letter and 1.2 or #label > 2 and 0.8 or 0.95)), ink, true)
                local j = Model.judgement_of(n.node)
                if j then
                    local bx, by, br = px + math.floor(r * 0.9), py - math.floor(r * 0.7), math.floor(r * 0.55)
                    bb:paintCircle(bx, by, br, Kit.BLACK); bb:paintCircle(bx, by, br - 3, Kit.WHITE)
                    Kit.text_centered(bb, bx, by, j.symbol, math.floor(br * 1.3), Kit.BLACK, true)
                end
            end
            self.nodes[#self.nodes + 1] = { x = px - cell / 2, y = py - cell / 2, w = cell, h = cell, node = n.node }
        end
    end

    -- more lines than room: say so, and let a tap move the window
    self.more_up, self.more_down = nil, nil
    local function pager(label, py)
        local px = Kit.mm(3.4)
        local w = Kit.text_width(bb, label, px, true) + Kit.mm(5)
        local rx = tx + T.w - w
        Kit.fill(bb, rx, py, w, Kit.mm(6), Kit.WHITE); Kit.border(bb, rx, py, w, Kit.mm(6), 2, Kit.BLACK)
        Kit.text_centered(bb, rx + w / 2, py + Kit.mm(3), label, px, Kit.BLACK, true)
        return { x = rx - Kit.mm(2), y = py - Kit.mm(1), w = w + Kit.mm(2), h = Kit.mm(8) }
    end
    if self.r0 > 0 then self.more_up = pager(self.r0 .. " more above", ty) end
    local below = layout.rows - self.r0 - rows
    if below > 0 then self.more_down = pager(below .. " more below", ty + T.h - Kit.mm(6)) end

    if #t.start.children == 0 then
        Kit.text_left(bb, tx + cell + Kit.mm(2), cy(0), "Each first move you try becomes a line: A, B, C\226\128\166", Kit.mm(3.8), Kit.DARK)
    end
end

-- -- the buttons ---------------------------------------------------------------

function View:button_items()
    local t = self.tryout
    local away = not t:at_start()
    local letter = t:letter()
    return {
        { id = "start", label = "MY MOVE", glyph = "back", weight = 2.6, enabled = away, primary = away },
        { id = "prev", glyph = "chevron_left", weight = 1.2, enabled = away },
        { id = "next", glyph = "chevron_right", weight = 1.2, enabled = #t:current().children > 0 },
        { id = "mark", label = "! ?", weight = 1.2, enabled = away },
        { id = "delete", glyph = "trash", weight = 1.2, enabled = away },
        { id = "choose", label = away and ("CHOOSE " .. letter) or "CHOOSE", glyph = "check", weight = 2.6, enabled = away },
        { id = "more", glyph = "more", weight = 1.2, enabled = true },
    }
end

function View:_paint_buttons(bb, x, y, B)
    local items, total = self:button_items(), 0
    for _, it in ipairs(items) do total = total + it.weight end
    local gap = Kit.mm(1.2)
    local unit = (B.w - gap * (#items - 1)) / total
    local bx = x + B.x
    for _, it in ipairs(items) do
        local w = math.floor(unit * it.weight)
        local by, h = y + B.y, B.h
        local ink = it.enabled and (it.primary and Kit.WHITE or Kit.BLACK) or Kit.MID
        Kit.fill(bb, bx, by, w, h, it.primary and Kit.BLACK or Kit.WHITE)
        Kit.border(bb, bx, by, w, h, 3, it.enabled and Kit.BLACK or Kit.LIGHT)
        local g = math.floor(h * 0.56)
        if it.glyph and it.label then
            local px = Kit.mm(3.9)
            local tw = Kit.text_width(bb, it.label, px, true)
            local left = bx + math.floor((w - g - Kit.mm(1) - tw) / 2)
            Topbar.glyph(bb, it.glyph, left, by + math.floor((h - g) / 2), g, ink)
            Kit.text_left(bb, left + g + Kit.mm(1), by + h / 2, it.label, px, ink, true)
        elseif it.glyph then
            Topbar.glyph(bb, it.glyph, bx + math.floor((w - g) / 2), by + math.floor((h - g) / 2), g, ink)
        else
            Kit.text_centered(bb, bx + w / 2, by + h / 2, it.label, Kit.mm(5), ink, true)
        end
        self.rects[#self.rects + 1] = { id = it.id, x = bx, y = by, w = w, h = h, enabled = it.enabled }
        bx = bx + w + gap
    end
end

function View:paintTo(bb, x, y)
    local L = View.layout(self.sw, self.sh, Kit.mm)
    self.lay, self.rects = L, {}
    Kit.fill(bb, x, y, self.sw, self.sh, Kit.WHITE)
    local board, state = self.tryout:board_state()
    for _, r in ipairs(Topbar.paint(bb, x, y, self.sw, { title = self.title or "Try moves", back = true, home = true, goto_menu = true,
            icons = { { label = "move " .. (self.tryout.start:move_number() + 1) } } })) do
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

local function inside(p, r) return r and p.x >= r.x and p.x < r.x + r.w and p.y >= r.y and p.y < r.y + r.h end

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
        local move = t:first_move()
        if move then
            self:close()
            if self.on_choose then self.on_choose(move) end
        end
    elseif id == "more" then self:more()
    end
end

function View:more()
    local t = self.tryout
    local choices = { { "pass", "Pass (" .. colour_name(t.game:current_color()) .. ")" } }
    if not t:at_start() then
        choices[#choices + 1] = { "note", "Note on this move" }
        choices[#choices + 1] = { "name", "Name this line" }
    end
    if #t.start.children > 0 then
        choices[#choices + 1] = { "save", "Save as an SGF\226\128\166" }
        choices[#choices + 1] = { "clear", "Delete all lines" }
    end
    self.choose("More", choices, function(id) if id then self:more_choice(id); self:update() end end)
end

function View:more_choice(id)
    local t = self.tryout
    if id == "pass" then t:pass()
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
    for _, r in ipairs(self.rects) do
        if inside(p, r) then
            if r.enabled == false then return true end
            if r.id == "back" then return self:close() end
            if r.id == "home" then if Topbar.hooks.home then Topbar.leave(self, Topbar.hooks.home) end; return true end
            if r.id == "goto" then Topbar.goto_menu(function(fn) Topbar.leave(self, fn) end); return true end
            self:button(r.id)
            self:update()
            return true
        end
    end
    if inside(p, self.more_up) then self.r0 = math.max(0, self.r0 - TREE_ROWS + 1); self.tryout:to_start(); self:update(); return true end
    if inside(p, self.more_down) then self.r0 = self.r0 + TREE_ROWS - 1; self.tryout:to_start(); self:update(); return true end
    for _, n in ipairs(self.nodes) do
        if inside(p, n) then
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

return View

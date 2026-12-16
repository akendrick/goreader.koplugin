--[[
    goreader/ui/gamedetails.lua - press and hold on a saved game (or a Go book): its board (or cover), everything about it, its marks,
    the boxes for its tags, and what can be done.

        UIManager:show(GameDetails:new{
            title = "Zed vs shrimphead",
            lines = { "Black:  Zed  (2d)", ... },            -- Library.details(entry)
            marks = { "ai-review", "played", ... },          -- the pictures the game carries
            board = function() -> { size, board, last } | nil,   -- its thumbnail
            cover = function(w, h) -> Blitbuffer | nil,          -- (a Go book) its cover, upright, instead of a board
            tags = { { id, label, mark, selected }, ... },   -- the boxes to choose the game's tags (any number can be chosen)
            on_toggle = function(id) end,                    -- a box was tapped: the caller changes the tag, then calls win:set{...}
            on_add = function() end,                         -- the plus box: a new tag of your own
            buttons = { { "open", "Open" }, { "delete", "Delete" }, { "close", "Close" } },
            on_action = function(id) end,                    -- a button (the window closes first)
            on_close = function() end })                     -- a tap outside the window, or Back

    A panel over the page it was opened from: the board at the left, the lines at the right, the marks under the board, the boxes
    for the tags (a picture and a name; inverted when chosen), large buttons along the bottom.
        win:set{ tags = ..., marks = ..., lines = ... }      -- show the changes
--]]
local InputContainer = require("ui/widget/container/inputcontainer")
local GestureRange   = require("ui/gesturerange")
local UIManager      = require("ui/uimanager")
local Geom           = require("ui/geometry")
local Screen         = require("device").screen
local Kit            = require("goreader.ui.kit")
local BoardView      = require("goreader.ui.boardview")
local Icons          = require("goreader.ui.icons")
local TagChips       = require("goreader.ui.tagchips")

local GameDetails = InputContainer:extend{ name = "goreader_gamedetails" }

-- The rectangles of the panel (pure): the board, the marks, the lines, the buttons
function GameDetails.layout(sw, sh, mm, n_lines, n_tags, upright)
    local margin = mm(5)
    local pad = mm(3)
    local w = sw - 2 * margin
    local board = upright and math.min(mm(38), math.floor(w * 0.27)) or math.min(mm(62), math.floor(w * 0.44))
    local board_h = upright and math.floor(board * 1.45) or board
    local line_h = mm(7.4)
    local body_h = math.max(board_h + mm(14), mm(12) + (n_lines or 10) * line_h)           -- the board and its marks, or the lines
    local chips_h = (n_tags and n_tags > 0) and (2 * mm(12.5) + mm(1.6)) or 0                -- two rows of boxes for the tags
    local button_h = mm(13)
    local h = pad + body_h + pad + (chips_h > 0 and (chips_h + pad) or 0) + button_h + pad
    local x, y = margin, math.max(mm(8), math.floor((sh - h) / 2))
    return {
        panel = { x = x, y = y, w = w, h = h },
        board = { x = x + pad, y = y + pad, size = board, h = board_h },
        marks = { x = x + pad, y = y + pad + board_h + mm(2), w = board, h = mm(11) },
        text = { x = x + pad + board + pad, y = y + pad, w = w - board - 3 * pad, line_h = line_h },
        chips = { x = x + pad, y = y + pad + body_h + pad, w = w - 2 * pad, h = chips_h, chip_h = mm(12.5), gap = mm(1.6) },
        buttons = { x = x + pad, y = y + h - pad - button_h, w = w - 2 * pad, h = button_h },
        pad = pad,
    }
end

function GameDetails:init()
    self.sw, self.sh = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.sw, h = self.sh }
    self.ges_events = { Tap = { GestureRange:new{ ges = "tap", range = self.dimen } } }
    self.key_events = { Close = { { "Back" } } }
    self.lay = GameDetails.layout(self.sw, self.sh, Kit.mm, #(self.lines or {}), #(self.tags or {}) + 1, self.cover ~= nil)
    self._rects, self._chips = {}, {}
end

function GameDetails:getSize() return self.dimen end

-- KOReader draws a window it is asked to show but does not send it to the e-ink screen: the window has to ask for that itself
function GameDetails:onShow()
    UIManager:setDirty(self, function() return "ui", self.dimen end)
    return true
end

-- Show changes (the tags, the marks, the lines) at once
function GameDetails:set(state)
    for k, v in pairs(state or {}) do self[k] = v end
    UIManager:setDirty(self, "ui")
end

function GameDetails:paintTo(bb, x, y)
    local L = self.lay
    local P = L.panel
    -- the panel: white, with a heavy edge
    Kit.fill(bb, x + P.x, y + P.y, P.w, P.h, Kit.BLACK)
    Kit.fill(bb, x + P.x + 3, y + P.y + 3, P.w - 6, P.h - 6, Kit.WHITE)
    -- a book's cover, upright
    if self.cover then
        if self.cover_img == nil then
            local ok, made = pcall(self.cover, L.board.size, L.board.h)
            self.cover_img = (ok and made) or false
        end
        local img = self.cover_img
        if img then
            local iw, ih = img:getWidth(), img:getHeight()
            local x0, y0 = x + L.board.x + math.floor((L.board.size - iw) / 2), y + L.board.y + math.floor((L.board.h - ih) / 2)
            bb:blitFrom(img, x0, y0, 0, 0, iw, ih)
            Kit.border(bb, x0, y0, iw, ih, 2, Kit.DARK)
        else
            Kit.border(bb, x + L.board.x, y + L.board.y, L.board.size, L.board.h, 2, Kit.DARK)
            local size = math.floor(L.board.size * 0.6)
            Icons.draw(bb, "book", x + L.board.x + math.floor((L.board.size - size) / 2), y + L.board.y + math.floor((L.board.h - size) / 2), size, Kit.WHITE)
        end
    end
    -- the board
    local b = (not self.cover) and self.board or false
    if type(b) == "function" then
        local ok, made = pcall(b)
        b = ok and made or false
        self.board = b
    end
    if b then
        local lay = BoardView.layout(L.board.size, b.size, { coords = false })
        BoardView.paint(bb, x + L.board.x, y + L.board.y, lay, b, {})
    elseif not self.cover then
        Kit.border(bb, x + L.board.x, y + L.board.y, L.board.size, L.board.size, 2, Kit.DARK)
    end
    -- its marks, under the board
    local sz = L.marks.h
    local gap = math.floor(sz * 0.18)
    local mx = x + L.marks.x
    for _, id in ipairs(self.marks or {}) do
        if mx + sz > x + L.marks.x + L.marks.w + gap then break end
        Icons.tag(bb, id, mx, y + L.marks.y, sz)
        mx = mx + sz + gap
    end
    -- the title and the lines
    local T = L.text
    local px = Kit.mm(4.7)
    Kit.text_left(bb, x + T.x, y + T.y + T.line_h * 0.5, self.title or "", math.floor(px * 1.2), Kit.BLACK, true, T.w)
    local ly = y + T.y + T.line_h * 1.6
    for _, line in ipairs(self.lines or {}) do
        Kit.text_left(bb, x + T.x, ly, line, px, Kit.BLACK, false, T.w)
        ly = ly + T.line_h
    end
    -- the boxes for the tags (a picture and a name, inverted when chosen), then the plus box for a tag of your own
    self._chips = {}
    local C = L.chips
    if C.h > 0 then
        local px_chip = Kit.mm(4.2)
        local cx, row = x + C.x, 0
        local boxes = {}
        for _, c in ipairs(self.tags or {}) do boxes[#boxes + 1] = c end
        boxes[#boxes + 1] = { id = "__add", label = "New tag", glyph = "plus" }
        for _, c in ipairs(boxes) do
            local w = TagChips.text_width(bb, c, C.chip_h, px_chip)
            if cx + w > x + C.x + C.w and cx > x + C.x then row = row + 1; cx = x + C.x end
            if row > 1 then break end
            local cy = y + C.y + row * (C.chip_h + C.gap)
            TagChips.text_chip(bb, cx, cy, w, C.chip_h, c, px_chip)
            self._chips[#self._chips + 1] = { id = c.id, x = cx, y = cy, w = w, h = C.chip_h }
            cx = cx + w + C.gap
        end
    end
    -- the buttons
    local B = L.buttons
    local items = {}
    for _, it in ipairs(self.buttons or {}) do items[#items + 1] = { it[1], it[2] } end
    self._rects = Kit.button_row(bb, x + B.x, y + B.y, B.w, B.h, items, Kit.mm(2))
end

function GameDetails:onTap(_, ges)
    local p = ges.pos
    local chip = Kit.hit(self._chips, p.x, p.y)
    if chip then
        if chip.id == "__add" then if self.on_add then Kit.safe(self.on_add) end
        elseif self.on_toggle then Kit.safe(function() self.on_toggle(chip.id) end) end
        return true
    end
    local r = Kit.hit(self._rects, p.x, p.y)
    if r then
        UIManager:close(self)
        UIManager:setDirty("all", "ui")
        if self.on_action then Kit.safe(function() self.on_action(r.id) end) end
        return true
    end
    local P = self.lay.panel
    if not Kit.inside(P, p.x, p.y) then return self:onClose() end
    return true
end

function GameDetails:onClose()
    UIManager:close(self)
    UIManager:setDirty("all", "ui")
    if self.on_close then Kit.safe(self.on_close) end
    return true
end

return GameDetails

--[[
    goreader/ui/gridscreen.lua - a page of game thumbnails (2 x 3 on the Forma).
    Each cell shows the board as it stands now, the opponent and whose move it
    is. Tap a cell to open that game.

        GridScreen:new{
            title = "Dragon Go Server", items = {
                { id, title, subtitle, mine = bool, board = {size, board, last} } },
            on_select = fn(item), on_close = fn(),
            buttons = { {id="list", label="List", icon = "list"}, {id="reload", label="Reload"} },   -- after Prev / page / Next (icons on the Elipsa)
            on_button = fn(id),                 (on_list / on_reload still work for those two)
            cols = 2, rows = 3, compact = false, -- compact: smaller caption text
            header_button = "+", on_header = fn(),  -- a button at the top right (e.g. "+")
            borders = true,                      -- false: no frame around each cell
            per_page = 6, on_view = fn(),        -- Elipsa: 1, 2, 4, 6, 9, 12, 16, 20, 25 or 30 games a page (a "view" button calls on_view to choose)
            checker = false,                     -- Elipsa: a light band behind every other row of games, like stripes
            title_scale = 1, subtitle_scale = 1, -- multiply the caption text sizes (0.7 = 30% smaller)
            empty_text = nil,                    -- shown when there are no items
        }
    An item's board may be a function returning the board: it is only called when the item is
    first drawn, so a long list costs nothing until its page is shown.
    An item with `named = true` (or `mine` set) is drawn the Elipsa's way: the name over the board on a gray screen; with
    `score` as well (saved games) the name is larger, on one line or two, and the final score is under the board, large.
    On the Elipsa a swipe left or right turns the page.
    An item may carry a picture instead of a board: image = function(width, height) -> Blitbuffer | nil
    (a book cover); when it gives nothing a plain book picture is drawn.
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
local DeviceProfile  = require("goreader.app.device_profile")
local Topbar         = require("goreader.ui.topbar")

local Grid = InputContainer:extend{
    name = "goreader_grid", title = "", items = {}, cols = 2, rows = 3,
    page = 1, on_select = nil, on_list = nil, on_reload = nil, on_close = nil,
    buttons = nil, on_button = nil, per_page = nil, on_view = nil, checker = false, compact = false, borders = true, header_button = nil, on_header = nil, on_mail = nil, home_action = nil, section = nil, banner = nil, title_scale = 1, subtitle_scale = 1, empty_text = nil,
}

--[[ Pure layout. Returns { header, footer, cells = { {x,y,w,h, board = {x,y,w}, caption = {x,y,w,h}} ... }, per_page } ]]
function Grid.layout(sw, sh, cols, rows, dp)
    dp = dp or function(n) return n end
    local pad = dp(10)
    local header_h, footer_h = dp(44), dp(84)          -- the header matches the game screens' (smaller than it was)
    local caption_h = dp(70)
    local top = header_h + pad
    local cell_w = math.floor((sw - (cols + 1) * pad) / cols)
    local cell_h = math.floor((sh - header_h - footer_h - (rows + 1) * pad) / rows)
    local cells = {}
    for r = 0, rows - 1 do
        for c = 0, cols - 1 do
            local x = pad + c * (cell_w + pad)
            local y = top + r * (cell_h + pad)
            local bw = math.min(cell_w - dp(12), cell_h - caption_h - dp(8))
            cells[#cells + 1] = {
                x = x, y = y, w = cell_w, h = cell_h,
                board = { x = x + math.floor((cell_w - bw) / 2), y = y + dp(6), w = bw },
                caption = { x = x + dp(8), y = y + dp(6) + bw + dp(2), w = cell_w - dp(16), h = caption_h },
            }
        end
    end
    return { sw = sw, sh = sh, pad = pad,
             header = { x = 0, y = 0, w = sw, h = header_h },
             footer = { x = 0, y = sh - footer_h, w = sw, h = footer_h },
             cells = cells, per_page = cols * rows }
end

--[[ The same page for the Elipsa 2E ("large" layout), sized in millimetres (`mm`: millimetres to pixels). The page holds
     more thumbnails (3 x 4 unless the caller asks otherwise) at about the same physical size as the Forma's. Same
     rectangles as layout(). ]]
-- Games per page a view can show, and the columns x rows each uses on a portrait page
-- (columns, rows); the larger ones are the Saved games', up to 6 across and 5 down
Grid.VIEWS = { [1] = { 1, 1 }, [2] = { 1, 2 }, [4] = { 2, 2 }, [6] = { 2, 3 }, [9] = { 3, 3 },
               [12] = { 3, 4 }, [16] = { 4, 4 }, [20] = { 5, 4 }, [25] = { 5, 5 }, [30] = { 6, 5 } }
local CAPTION_MM = { [1] = 14, [2] = 12, [4] = 11 }              -- fewer, bigger cells get bigger captions

-- aspect: the height of a picture for each unit of its width (books: about 1.45, upright), nil for a square board
function Grid.layout_large(sw, sh, cols, rows, mm, aspect)
    mm = mm or function(n) return math.floor(n * 8.937 + 0.5) end
    local pad = mm(1.2)
    local header_h, footer_h = Topbar.height(mm), Topbar.height(mm)        -- icons along the top; the page icons in a row along the bottom
    local caption_h = mm(CAPTION_MM[cols * rows] or 9.5)
    if aspect then caption_h = math.max(caption_h, mm(13.5)) end            -- the title may take two lines
    local top = header_h + pad
    local cell_w = math.floor((sw - (cols + 1) * pad) / cols)
    local cell_h = math.floor((sh - header_h - footer_h - (rows + 1) * pad) / rows)
    local cells = {}
    for r = 0, rows - 1 do
        for c = 0, cols - 1 do
            local x = pad + c * (cell_w + pad)
            local y = top + r * (cell_h + pad)
            local avail_h = cell_h - caption_h - mm(1.5)
            local bw, bh
            if aspect then
                bh = math.min(avail_h, math.floor((cell_w - mm(1.5)) * aspect)); bw = math.floor(bh / aspect)
            else
                bw = math.min(cell_w - mm(1.5), avail_h); bh = bw
            end
            local by = y + math.max(mm(0.7), math.floor((cell_h - (bh + mm(0.3) + caption_h)) / 2))      -- centred in its cell
            cells[#cells + 1] = {
                x = x, y = y, w = cell_w, h = cell_h, row = r, col = c,
                board = { x = x + math.floor((cell_w - bw) / 2), y = by, w = bw, h = bh },
                caption = { x = x + mm(2), y = by + bh + mm(0.3), w = cell_w - mm(3), h = caption_h },
            }
        end
    end
    return { sw = sw, sh = sh, pad = pad, large = true,
             header = { x = 0, y = 0, w = sw, h = header_h },
             footer = { x = 0, y = sh - footer_h, w = sw, h = footer_h },
             aspect_cells = aspect ~= nil,
             cells = cells, per_page = cols * rows }
end

function Grid:init()
    self.sw, self.sh = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.sw, h = self.sh }
    self.ges_events = { Tap = { GestureRange:new{ ges = "tap", range = self.dimen } } }
    if DeviceProfile.large() then       -- swiping left or right turns the page (the Forma's page is as it was)
        self.ges_events.Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } }
        -- pressing and holding on a game (the caller says what that does)
        if rawget(self, "on_hold") then self.ges_events.Hold = { GestureRange:new{ ges = "hold", range = self.dimen } } end
    end
    self.key_events = {
        Back = { { "Back" } },
        Next = { { { "RPgFwd", "LPgFwd" } }, event = "NavKey", args = "next" },
        Prev = { { { "RPgBack", "LPgBack" } }, event = "NavKey", args = "prev" },
    }
    if DeviceProfile.large() then
        local cols, rows = rawget(self, "cols") or 3, rawget(self, "rows") or 4      -- the caller's choice, else 3 x 4
        local view = Grid.VIEWS[rawget(self, "per_page") or 0]
        if view then cols, rows = view[1], view[2] end                               -- or a games-per-page view
        self.cols, self.rows = cols, rows
    end
    self:_layout()
    self._rects = { cells = {}, buttons = {} }
    self.buttons = self.buttons or { { id = "list", label = "List" }, { id = "reload", label = "Reload" } }
end

--[[ Where everything goes. A banner (a bar with a few words that can be tapped, above the games) takes its room from the games: the page is
     laid out a little shorter and moved down under it. ]]
function Grid:_layout()
    local bh = self.banner and (DeviceProfile.large() and Kit.mm(11) or Kit.dp(56)) or 0
    local lay
    if DeviceProfile.large() then
        lay = Grid.layout_large(self.sw, self.sh - bh, self.cols, self.rows, Kit.mm, rawget(self, "portrait"))
    else
        lay = Grid.layout(self.sw, self.sh - bh, self.cols, self.rows, Kit.dp)
    end
    if bh > 0 then
        for _, cell in ipairs(lay.cells) do
            cell.y = cell.y + bh
            if cell.board then cell.board.y = cell.board.y + bh end
            if cell.caption then cell.caption.y = cell.caption.y + bh end
        end
        if lay.footer then lay.footer.y = lay.footer.y + bh end
        lay.banner = { x = 0, y = lay.header and lay.header.h or 0, w = self.sw, h = bh }
    end
    self.lay = lay
end

-- Put a banner up, change it or take it away
function Grid:set_banner(banner)
    self.banner = banner
    self:_layout()
    self.page = math.min(self.page, self:page_count())
    UIManager:setDirty(self, "ui")
end

function Grid:_paint_banner(bb, x, y)
    local B = self.lay.banner
    self._rects.banner = nil
    if not (B and self.banner) then return end
    Kit.fill(bb, x + B.x, y + B.y, B.w, B.h, Kit.BLACK)
    local px = math.floor(B.h * 0.4)
    Kit.text_centered(bb, x + B.x + B.w / 2, y + B.y + B.h / 2, Kit.fit(bb, self.banner.text, px, B.w - px, true), px, Kit.WHITE, true)
    self._rects.banner = { x = x + B.x, y = y + B.y, w = B.w, h = B.h }
end

function Grid:page_count() return math.max(1, math.ceil(#self.items / self.lay.per_page)) end
function Grid:getSize() return self.dimen end

function Grid:goto_page(p)
    p = math.max(1, math.min(self:page_count(), p))
    if p == self.page then return end
    self.page = p
    UIManager:setDirty(self, "ui")
end

-- A swipe to the left goes on to the next page, to the right back to the one before; others are not used here
function Grid:onSwipe(_, ges)
    if self.closed then return true end
    if self.filter_open then return true end
    local d = ges and ges.direction
    if d == "west" then self:goto_page(self.page + 1)
    elseif d == "east" then self:goto_page(self.page - 1) end
    return true
end

function Grid:onNavKey(dir)
    self:goto_page(self.page + (dir == "next" and 1 or -1))
    return true
end

--[[ A saved game's final score under its board, as large as the caption has room for ("W+3.5", "B+R", "unfinished"). The
     name is over the board (see the overlay in _paint_cell). ]]
function Grid:_paint_score_below(bb, x, y, w, h, item)
    local px = math.min(Kit.mm(5.2), math.max(Kit.mm(3.2), math.floor(h * 0.5)))
    local text = item.score or ""
    local fit = Kit.fit(bb, text, px, w, true)
    if fit ~= text then                                           -- too wide: smaller, down to a limit, then cut
        px = math.max(Kit.mm(2.8), math.floor(px * w / math.max(1, Kit.text_width(bb, text, px, true))))
    end
    Kit.text_centered(bb, x + w / 2, y + h * 0.4, Kit.fit(bb, text, px, w, true), px, item.mine and Kit.WHITE or Kit.BLACK, true)
end

function Grid:_paint_cell(bb, x, y, cell, item)
    local thick = item.mine and 5 or 2
    -- A game on the large screen (Dragon Go Server's items say whether it is your move; saved games say `named`): the opponent's name is large, in
    -- a gray screen over the top of the board (the board shows through), and a game waiting for you is a black tile with white text.
    local named = self.lay.large and (item.mine ~= nil or item.named) and item.board ~= nil and cell.row ~= nil
    -- stripes: every other row of games has a light band right across the page (drawn once, by the row's first cell)
    if self.checker and cell.row and cell.row % 2 == 0 and cell.col == 0 then
        local gap = self.lay.pad or 0
        Kit.fill(bb, x, y + cell.y - math.floor(gap / 2), self.sw, cell.h + gap, Kit.ZEBRA)
    end
    if named and item.mine then Kit.fill(bb, x + cell.x, y + cell.y, cell.w, cell.h, Kit.BLACK) end
    if self.borders == false and item.mine and cell.row and not named then    -- no frame: your move shows as a bar down the side
        Kit.fill(bb, x + cell.x, y + cell.y, Kit.mm(1.2), cell.h, Kit.BLACK)
    end
    if self.borders ~= false then Kit.border(bb, x + cell.x, y + cell.y, cell.w, cell.h, thick, Kit.BLACK) end
    if item.image ~= nil then
        local box = cell.board
        local img = item._img
        if img == nil then
            local ok, made = pcall(item.image, box.w, box.h or box.w)
            img = (ok and made) or false
            item._img = img
        end
        local bh = box.h or box.w
        if img then
            local iw, ih = img:getWidth(), img:getHeight()
            local x0, y0 = x + box.x + math.floor((box.w - iw) / 2), y + cell.board.y + math.floor((bh - ih) / 2)
            bb:blitFrom(img, x0, y0, 0, 0, iw, ih)
            Kit.border(bb, x0, y0, iw, ih, 2, Kit.DARK)
        else
            local size = math.floor(math.min(box.w, bh) * 0.6)
            Kit.border(bb, x + box.x, y + box.y, box.w, bh, 2, Kit.DARK)
            Icons.draw(bb, "book", x + box.x + math.floor((box.w - size) / 2), y + box.y + math.floor((bh - size) / 2), size, Kit.WHITE)
        end
    end
    local b = item.board
    if type(b) == "function" then
        local ok, made = pcall(b)
        b = ok and made or false
        item.board = b
    end
    if b then
        local lay = BoardView.layout(cell.board.w, b.size, { coords = false })
        BoardView.paint(bb, x + cell.board.x, y + cell.board.y, lay, b, {})
    end
    local c = cell.caption
    local bulb = math.floor(cell.board.w * 0.34)
    if named then
        -- the opponent's name is laid over the top of the board on a gray screen (fine lines, so the whole board still
        -- shows through); the letters have a white edge so they read over stones and lines alike
        local bw = cell.board.w
        local bx, by, bar = x + cell.board.x, y + cell.board.y, math.floor(cell.board.w * 0.17)
        local px = math.floor(bar * 0.7)
        local room = bw - Kit.mm(3) - (item.analysed and bulb or 0)
        local nx, name = bx + Kit.mm(1.5), item.title or ""
        local lines = { name }
        if item.score then
            -- saved games: a taller screen with larger letters, on two lines when the name will not go on one
            px = math.max(px, Kit.mm(3.4))
            if Kit.text_width(bb, name, px, true) > room then
                local two = Kit.wrap(bb, name, px, room, true)
                if #two > 1 then
                    lines = { two[1], table.concat(two, " ", 2) }
                end
            end
            bar = math.floor(#lines * px * 1.2 + Kit.mm(1.2))
        end
        for yy = 0, bar - 1, 2 do Kit.fill(bb, bx, by + yy, bw, 1, Kit.MID) end
        for li, line in ipairs(lines) do
            local ny = by + Kit.mm(0.6) + (li - 0.5) * px * 1.2
            if #lines == 1 then ny = by + bar / 2 end
            for _, d in ipairs({ { -2, 0 }, { 2, 0 }, { 0, -2 }, { 0, 2 }, { -2, -2 }, { 2, 2 }, { -2, 2 }, { 2, -2 } }) do
                Kit.text_left(bb, nx + d[1], ny + d[2], line, px, Kit.WHITE, true, room)
            end
            Kit.text_left(bb, nx, ny, line, px, Kit.BLACK, true, room)
        end
    end
    if item.marks and #item.marks > 0 then             -- the marks of a game, along the bottom edge of its board
        local bx, bw = x + cell.board.x, cell.board.w
        local sz = math.floor(bw * 0.2)
        local gap = math.floor(sz * 0.12)
        local mx, my = bx + gap, y + cell.board.y + (cell.board.h or bw) - sz - gap
        for _, id in ipairs(item.marks) do
            if mx + sz > bx + bw then break end
            Icons.tag(bb, id, mx, my, sz)
            mx = mx + sz + gap
        end
    elseif item.analysed then                          -- over the board's upper right corner
        Icons.gear_bulb(bb, x + cell.board.x + cell.board.w - bulb, y + cell.board.y, bulb)
    end
    if named and item.score then
        self:_paint_score_below(bb, x + c.x, y + c.y, c.w, c.h, item)
        return
    end
    if self.lay.large and self.lay.aspect_cells then
        -- upright pictures (books): the title below, on two lines when it needs them, then a small line (author, size)
        local px = Kit.mm(3.7)
        local lines = Kit.wrap(bb, item.title or "", px, c.w, true)
        local ly = y + c.y + px * 0.7
        for i = 1, math.min(2, #lines) do
            local line = lines[i]
            if i == 2 and #lines > 2 then line = Kit.fit(bb, table.concat(lines, " ", 2), px, c.w, true) end
            Kit.text_left(bb, x + c.x, ly, line, px, Kit.BLACK, true, c.w)
            ly = ly + px * 1.25
        end
        if (item.subtitle or "") ~= "" then
            Kit.text_left(bb, x + c.x, ly + px * 0.15, item.subtitle, math.floor(px * 0.82), Kit.DARK, false, c.w)
        end
        return
    end
    if named then
        Kit.text_left(bb, x + c.x, y + c.y + c.h * 0.45, item.subtitle or "", math.floor(c.h * 0.34),
            item.mine and Kit.WHITE or Kit.DARK, true, c.w)
        return
    end
    local base = math.floor(c.h * (self.compact and 0.28 or 0.36))
    local ts, ss = self.title_scale or 1, self.subtitle_scale or 1
    if ts == 1 and ss == 1 then
        Kit.text_left(bb, x + c.x, y + c.y + c.h * 0.28, item.title or "", base, Kit.BLACK, not self.compact, c.w)
        Kit.text_left(bb, x + c.x, y + c.y + c.h * 0.74, item.subtitle or "", math.floor(base * (self.compact and 1.0 or 0.88)), item.mine and Kit.BLACK or Kit.DARK, item.mine or self.compact, c.w)
    else
        -- scaled text: the second line sits just under the first
        local tpx = math.max(8, math.floor(base * ts))
        local spx = math.max(7, math.floor(base * (self.compact and 1.0 or 0.88) * ss))
        local ty = y + c.y + tpx
        Kit.text_left(bb, x + c.x, ty, item.title or "", tpx, Kit.BLACK, not self.compact, c.w)
        Kit.text_left(bb, x + c.x, ty + tpx * 0.5 + spx * 0.9, item.subtitle or "", spx, item.mine and Kit.BLACK or Kit.DARK, item.mine or self.compact, c.w)
    end
end

-- A game chosen for deleting: a heavy edge round its board and a large check mark in the middle of it
function Grid:_paint_checked(bb, x, y, cell)
    local b = cell.board
    local w, h = b.w, b.h or b.w
    Kit.border(bb, x + b.x, y + b.y, w, h, math.max(4, Kit.mm(0.9)), Kit.BLACK)
    local r = math.floor(math.min(w, h) * 0.24)
    local cx, cy = x + b.x + math.floor(w / 2), y + b.y + math.floor(h / 2)
    bb:paintCircle(cx, cy, r + math.max(3, Kit.mm(0.6)), Kit.WHITE)
    bb:paintCircle(cx, cy, r, Kit.BLACK)
    local g = math.floor(r * 1.5)
    Topbar.glyph(bb, "check", cx - math.floor(g / 2), cy - math.floor(g / 2), g, Kit.WHITE)
end

function Grid:paintTo(bb, x, y)
    local L = self.lay
    Kit.fill(bb, x, y, self.sw, self.sh, Kit.WHITE)
    self._rects = { cells = {}, buttons = {} }
    self:_paint_banner(bb, x, y)

    if L.large then
        self:_paint_topbar(bb, x, y)
    else
        -- header
        local hpx = math.floor(L.header.h * 0.42)
        self._rects.back = { x = x, y = y, w = L.header.h * 1.8, h = L.header.h }
        Kit.text_left(bb, x + Kit.dp(12), y + L.header.h / 2, "‹ Back", hpx, Kit.BLACK, true)
        local side = L.header.h * 1.8
        if self.header_button then
            self._rects.header_button = { x = x + self.sw - side, y = y, w = side, h = L.header.h }
            Kit.text_right(bb, x + self.sw - Kit.dp(18), y + L.header.h / 2, self.header_button, math.floor(L.header.h * 0.62), Kit.BLACK, true)
        end
        Kit.text_centered(bb, x + self.sw / 2, y + L.header.h / 2, Kit.fit(bb, self.title, hpx, self.sw - 2 * side, true), hpx, Kit.BLACK, true)
        Kit.fill(bb, x, y + L.header.h - 2, self.sw, 2, Kit.BLACK)
    end

    if #self.items == 0 and self.empty_text then
        Kit.text_centered(bb, x + self.sw / 2, y + self.sh * 0.4, self.empty_text, math.floor(L.header.h * 0.42), Kit.DARK, true)
    end

    -- cells for this page
    local first = (self.page - 1) * L.per_page
    for i = 1, L.per_page do
        local item, cell = self.items[first + i], L.cells[i]
        if item then
            self:_paint_cell(bb, x, y, cell, item)
            if self.selecting and self.selected[item.id] then self:_paint_checked(bb, x, y, cell) end
            self._rects.cells[#self._rects.cells + 1] = { x = x + cell.x, y = y + cell.y, w = cell.w, h = cell.h, item = item }
        end
    end

    if not L.large then self:_paint_footer(bb, x, y) end
    if self.filter_open and self.filter_menu then self:_paint_filter(bb, x, y) end
end

-- The Forma's row of text buttons along the bottom
function Grid:_paint_footer(bb, x, y)
    local f = self.lay.footer
    local more = self:page_count() > 1
    local items = {
        { "prev", "‹ Prev", (more and self.page > 1) and "normal" or "disabled" },
        { "page", self.page .. " / " .. self:page_count(), "disabled" },
        { "next", "Next ›", (more and self.page < self:page_count()) and "normal" or "disabled" },
    }
    for _, b in ipairs(self.buttons) do items[#items + 1] = { b.id, b.label, b.style or "normal" } end
    self._rects.buttons = Kit.button_row(bb, x + self.lay.pad, y + f.y + Kit.dp(8), self.sw - 2 * self.lay.pad, f.h - Kit.dp(16), items, Kit.dp(8))
end

-- What a caller's button looks like as an icon
local ICON_FOR = { list = "list", reload = "refresh", view = "grid", scan = "scan", search = "search", delete = "trash" }

-- The Elipsa's icons: Back, Home, the title and Go to along the top; paging and the caller's buttons (List, Reload,
-- View, +) in a row along the bottom, under the thumb
function Grid:_paint_topbar(bb, x, y)
    local more = self:page_count() > 1
    local icons = {
        { id = "prev", glyph = "chevron_left", enabled = more and self.page > 1 },
        { id = "page", label = self.page .. "/" .. self:page_count() },
        { id = "next", glyph = "chevron_right", enabled = more and self.page < self:page_count() },
        { sep = true },
    }
    for _, b in ipairs(self.buttons) do
        icons[#icons + 1] = { id = b.id, glyph = b.icon or ICON_FOR[b.id] or "menu", style = b.style, enabled = b.enabled, badge = b.badge }
    end
    if self.filter_menu then
        -- the funnel, just before the last icon; framed while only some of the games are being shown
        local on = self.filter_open
        for _, c in ipairs(self.filter_menu.chips or {}) do on = on or c.selected end
        table.insert(icons, #icons, { id = "filter", glyph = "filter", on = on and true or false })
    end
    if self.header_button then icons[#icons + 1] = { id = "header", glyph = "plus" } end
    local title = self.title
    if self.selecting then title = "Select games to delete" end
    local rects = Topbar.paint(bb, x, y, self.sw, { title = title, back = true, home = true, goto_menu = true, icons = Topbar.section_icons(self) })
    local f = self.lay.footer
    local row = self.selecting and self:_paint_select_row(bb, x, y + f.y, icons) or Topbar.paint_bottom(bb, x, y + f.y, self.sw, { icons = icons })
    for _, r in ipairs(row) do rects[#rects + 1] = r end
    self._rects.buttons = rects
end

-- The bottom row while games are being chosen for deleting: the paging icons, Cancel, and the garbage can grown into the
-- button that deletes what is chosen (grey until something is)
function Grid:_paint_select_row(bb, x, y, icons)
    local mm, h = Kit.mm, self.lay.footer.h
    local n = self:selected_count()
    local paging = math.floor(self.sw * 0.36)
    local rects = Topbar.paint_bottom(bb, x, y, paging, { icons = { icons[1], icons[2], icons[3] } })
    Kit.fill(bb, x + paging, y, self.sw - paging, h, Kit.WHITE)
    Kit.fill(bb, x + paging, y, self.sw - paging, 2, Kit.BLACK)
    local m, px = mm(1.5), mm(4.3)
    local bh = h - 2 * m
    local cw = math.floor(self.sw * 0.19)
    local cx = x + paging + m
    Kit.fill(bb, cx, y + m, cw, bh, Kit.WHITE)
    Kit.border(bb, cx, y + m, cw, bh, 3, Kit.BLACK)
    Kit.text_centered(bb, cx + cw / 2, y + m + bh / 2, "Cancel", px, Kit.BLACK, true)
    rects[#rects + 1] = { id = "select_cancel", x = cx, y = y, w = cw, h = h, enabled = true }
    local dx = cx + cw + m
    local dw = x + self.sw - m - dx
    local ink = n > 0 and Kit.WHITE or Kit.GRAY
    Kit.fill(bb, dx, y + m, dw, bh, n > 0 and Kit.BLACK or Kit.PALE)
    Kit.border(bb, dx, y + m, dw, bh, 3, n > 0 and Kit.BLACK or Kit.MID)
    local label = n > 1 and ("Delete " .. n .. " selected games") or "Delete selected game"
    local icon, gap = math.floor(bh * 0.7), mm(1.5)
    label = Kit.fit(bb, label, px, dw - icon - gap - 2 * m, true)
    local tw = Kit.text_width(bb, label, px, true)
    local left = dx + math.floor((dw - icon - gap - tw) / 2)
    Topbar.glyph(bb, "trash", left, y + m + math.floor((bh - icon) / 2), icon, ink)
    Kit.text_left(bb, left + icon + gap, y + m + bh / 2, label, px, ink, true)
    rects[#rects + 1] = { id = "select_delete", x = dx, y = y, w = dw, h = h, enabled = n > 0 }
    return rects
end

-- The pop-up above the funnel (the Elipsa's Saved games): a box for each tag, a picture and a name in two columns, inverted when
-- it is chosen; under them "Show all games" and "New tag". The page stays where it is underneath.
-- self.filter_menu = { chips = { { id, label, mark, selected } }, on_toggle(id), on_none(), on_add() }
function Grid:_paint_filter(bb, x, y)
    local fm, mm = self.filter_menu, Kit.mm
    local chips = fm.chips or {}
    local pad, gap, px = mm(2), mm(1.5), mm(4.3)
    local ch = mm(11)
    local boxes = {}
    for _, c in ipairs(chips) do boxes[#boxes + 1] = c end
    local n_tags = #boxes
    boxes[#boxes + 1] = { id = "__none", label = "Show all games", glyph = "grid" }
    boxes[#boxes + 1] = { id = "__add", label = "New tag", glyph = "plus" }
    local cw = 0
    for _, c in ipairs(boxes) do cw = math.max(cw, TagChips.text_width(bb, c, ch, px)) end
    cw = math.min(cw, math.floor((self.sw - 2 * pad - gap - mm(4)) / 2))
    local tag_rows = math.ceil(n_tags / 2)
    local w = 2 * pad + 2 * cw + gap
    local h = 2 * pad + (tag_rows + 1) * ch + tag_rows * gap + gap
    local f = self.lay.footer
    local mid = self.sw / 2
    for _, r in ipairs(self._rects.buttons) do if r.id == "filter" then mid = r.x - x + r.w / 2 end end
    local px0 = x + math.max(mm(1), math.min(self.sw - w - mm(1), math.floor(mid - w / 2)))
    local py0 = y + f.y - h - mm(1)
    Kit.fill(bb, px0, py0, w, h, Kit.BLACK)
    Kit.fill(bb, px0 + 3, py0 + 3, w - 6, h - 6, Kit.WHITE)
    local rects = {}
    local function put(c, i, top)
        local bx, by = px0 + pad + (i % 2) * (cw + gap), top + math.floor(i / 2) * (ch + gap)
        local shown = { id = c.id, mark = c.mark, glyph = c.glyph, selected = c.selected,
                        label = Kit.fit(bb, c.label, px, cw - math.floor(ch * 0.74) - mm(5), true) }
        TagChips.text_chip(bb, bx, by, cw, ch, shown, px)
        rects[#rects + 1] = { id = c.id, x = bx, y = by, w = cw, h = ch }
    end
    for i = 1, n_tags do put(boxes[i], i - 1, py0 + pad) end
    local last = py0 + pad + tag_rows * (ch + gap) + gap
    Kit.fill(bb, px0 + pad, last - gap, w - 2 * pad, 2, Kit.MID)
    put(boxes[n_tags + 1], 0, last); put(boxes[n_tags + 2], 1, last)
    self._rects.filter = { panel = { x = px0, y = py0, w = w, h = h }, boxes = rects }
end

function Grid:set_filter_open(open)
    self.filter_open = open or false
    UIManager:setDirty(self, "ui")
end

-- A tap while the pop-up is up: a box does its thing (the pop-up stays, so that more can be chosen), outside puts it away
function Grid:_filter_tap(p)
    local F, fm = self._rects.filter, self.filter_menu
    local hit = F and Kit.hit(F.boxes, p.x, p.y)
    if hit then
        if hit.id == "__add" then if fm.on_add then Kit.safe(fm.on_add) end
        elseif hit.id == "__none" then
            if fm.on_none then Kit.safe(fm.on_none) end
            self:set_filter_open(false)
        elseif fm.on_toggle then Kit.safe(function() fm.on_toggle(hit.id) end) end
    elseif not (F and Kit.inside(F.panel, p.x, p.y)) then
        self:set_filter_open(false)
    end
end

-- Choosing games to delete, on this page: a tap on a game ticks or unticks it
function Grid:set_selecting(on)
    self.selecting, self.selected, self.filter_open = on or false, {}, false
    UIManager:setDirty(self, "ui")
end

function Grid:selected_count()
    local n = 0
    for _ in pairs(self.selected or {}) do n = n + 1 end
    return n
end

function Grid:selected_items()
    local out = {}
    for _, item in ipairs(self.items) do if (self.selected or {})[item.id] then out[#out + 1] = item end end
    return out
end

-- Show another list of games on this page (for instance after a tag was chosen), from the first page
function Grid:set_items(items, empty_text)
    self.items = items
    self.empty_text = empty_text
    self.page = 1
    UIManager:setDirty(self, "ui")
end

function Grid:set_filter(menu)
    self.filter_menu = menu
    UIManager:setDirty(self, "ui")
end

function Grid:onTap(_, ges)
    local p = ges.pos
    if self.filter_open and self.filter_menu then self:_filter_tap(p); return true end
    if self._rects.back and Kit.hit({ self._rects.back }, p.x, p.y) then self:close(); return true end
    if self._rects.header_button and Kit.hit({ self._rects.header_button }, p.x, p.y) then
        if self.on_header then self:_leave(self.on_header) end
        return true
    end
    local bn = self._rects.banner
    if bn and Kit.hit({ bn }, p.x, p.y) then
        if self.banner and self.banner.on_tap then Kit.safe(self.banner.on_tap) end
        return true
    end
    local b = Kit.hit(self._rects.buttons, p.x, p.y)
    if b then
        if b.enabled == false or b.id == "page" then return true end
        if b.id == "back" and self.selecting then self:set_selecting(false)
        elseif b.id == "back" then self:close()
        elseif b.id == "filter" then self:set_filter_open(true)
        elseif b.id == "select_cancel" then self:set_selecting(false)
        elseif b.id == "select_delete" then
            if self.on_delete_selected then Kit.safe(function() self.on_delete_selected(self:selected_items()) end) end
        elseif b.id == "home" then local home = self.home_action or Topbar.hooks.home; if home then self:_going(home) end
        elseif b.id == "goto" then Topbar.goto_menu(function(fn) self:_going(fn) end, self.section)
        elseif b.id == "wifi" then Topbar.tap_wifi(self)
        elseif b.id == "header" then if self.on_header then self:_leave(self.on_header) end
        elseif b.id == "prev" then self:goto_page(self.page - 1)
        elseif b.id == "next" then self:goto_page(self.page + 1)
        elseif b.id == "delete" and rawget(self, "on_delete_selected") and self.lay.large then self:set_selecting(true)
        elseif b.id == "view" and self.on_view then self:_leave(self.on_view)
        elseif b.id == "mail" and self.on_mail then Kit.safe(self.on_mail)            -- the messages open over this page
        else
            local fn = (self.on_button and function() self.on_button(b.id) end)
                or (b.id == "list" and self.on_list) or (b.id == "reload" and self.on_reload)
            if fn and b.id == "reload" and self.stay_on_reload then
                -- Reload: this page stays up while the games load, and the caller replaces it when the new one is ready
                if not self.reloading then self.reloading = true; Kit.safe(fn) end
            elseif fn then self:_leave(fn) end
        end
        return true
    end
    local cell = Kit.hit(self._rects.cells, p.x, p.y)
    if cell and self.selecting then
        local id = cell.item.id
        self.selected[id] = (not self.selected[id]) or nil
        UIManager:setDirty(self, "ui")
        return true
    end
    if cell and self.on_select then self:_leave(function() self.on_select(cell.item) end) end
    return true
end

-- Press and hold on a game
function Grid:onHold(_, ges)
    if self.selecting or self.filter_open then return true end
    local cell = ges and ges.pos and Kit.hit(self._rects.cells, ges.pos.x, ges.pos.y)
    if cell and self.on_hold then Kit.safe(function() self.on_hold(cell.item) end) end      -- this page stays up behind the window
    return true
end

-- Close this page, then do what was asked (the caller shows the next screen)
-- Home and the menu: the page is left for somewhere else altogether (`on_leave` lets the app drop what it is still doing)
function Grid:_going(fn)
    if self.closed then return end
    if self.on_leave then Kit.safe(self.on_leave) end
    self:_leave(fn)
end

function Grid:_leave(fn)
    if self.closed then return end
    self.closed = true
    UIManager:close(self)
    UIManager:setDirty("all", "full")
    Kit.safe(fn)
end

function Grid:onBack()
    if self.filter_open then self:set_filter_open(false)
    elseif self.selecting then self:set_selecting(false)
    else self:close() end
    return true
end

function Grid:close()
    if self.closed then return end
    self.closed = true
    UIManager:close(self)
    UIManager:setDirty("all", "full")
    if self.on_close then Kit.safe(self.on_close) end
end

Topbar.network_handlers(Grid)

return Grid

--[[
    goreader/ui/boardview.lua - draws a Go position. No state of its own.

        local lay = BoardView.layout(width, size, {coords = true})
        BoardView.paint(bb, x, y, lay, state, opts)
        local col, row = BoardView.point_at(lay, px - x, py - y)

    state = {
      size, board = rows of "B"/"W"/false,            required
      last   = { col, row, color } | { pass = true },   marker on the last move
      marks  = { {kind="TR"|"SQ"|"CR"|"MA"|"LB", col,row,text} },
      focus  = { col,row,color },   slightly dim the board (80% ink), draw this stone at full strength
      cross  = { col,row },         draw the row and column through this point in bold, with its two labels (nothing is dimmed)
      pending = { col,row,color },  a move chosen but not yet confirmed: ringed, board not dimmed
      candidates = { {col,row,label,winrate,played} }, engine suggestions (A, B, ...)
      variations = { {col,row,label} },                 next-move choices (A, B, ...)
      dead   = { ["c,r"] = true },                      stones marked dead (scoring)
      territory = { ["c,r"] = "B"|"W" },                scoring overlay
      numbers = { ["c,r"] = n },                        move numbers on stones
    }
--]]

local Kit = require("goreader.ui.kit")

local BoardView = {}

-- Do boards show the letters and numbers along the edges? A setting (Settings > Board coordinates);
-- the device side points this at the saved value. Go books draw their own boards and are not affected.
BoardView.show_coordinates = function() return true end

local STARS = {
    [9]  = { { 3, 3 }, { 7, 3 }, { 5, 5 }, { 3, 7 }, { 7, 7 } },
    [13] = { { 4, 4 }, { 10, 4 }, { 7, 7 }, { 4, 10 }, { 10, 10 } },
    [19] = { { 4, 4 }, { 10, 4 }, { 16, 4 }, { 4, 10 }, { 10, 10 }, { 16, 10 }, { 4, 16 }, { 10, 16 }, { 16, 16 } },
}
local LETTERS = "ABCDEFGHJKLMNOPQRST"

-- ---------------------------------------------------------------------------
-- Geometry
-- ---------------------------------------------------------------------------

function BoardView.layout(width, size, opts)
    opts = opts or {}
    local label = (opts.coords ~= false) and math.floor(width * 0.045) or 0
    local cell = (width - label) / size
    return {
        width = width, size = size, label = label, cell = cell,
        ox = label + cell / 2, oy = label + cell / 2,        -- first intersection
        r = math.floor(cell * 0.47),
        height = math.floor(label + cell * size),
        coords = label > 0,
    }
end

function BoardView.px(lay, col, row)
    return math.floor(lay.ox + (col - 1) * lay.cell + 0.5), math.floor(lay.oy + (row - 1) * lay.cell + 0.5)
end

-- (col,row) for a point relative to the board's top-left, or nil
function BoardView.point_at(lay, rx, ry)
    local col = math.floor((rx - lay.ox) / lay.cell + 0.5) + 1
    local row = math.floor((ry - lay.oy) / lay.cell + 0.5) + 1
    if col < 1 or col > lay.size or row < 1 or row > lay.size then return nil end
    return col, row
end

-- ---------------------------------------------------------------------------
-- Painting
-- ---------------------------------------------------------------------------

local function disc(bb, cx, cy, r, color) if r > 0 then bb:paintCircle(cx, cy, r, color) end end

local function stone(bb, cx, cy, r, colour, ink, thick)
    if colour == "B" then
        disc(bb, cx, cy, r, ink)
    else
        disc(bb, cx, cy, r, ink)
        disc(bb, cx, cy, r - (thick or math.max(2, math.floor(r * 0.12))), Kit.WHITE)
    end
end

-- A stone of a variation (see Kit.TRIED_*)
local function tried_stone(bb, cx, cy, r, colour, thick)
    if colour == "B" then
        disc(bb, cx, cy, r, Kit.TRIED_DARK)
    else
        disc(bb, cx, cy, r, Kit.TRIED_LINE)
        disc(bb, cx, cy, r - (thick or math.max(2, math.floor(r * 0.12))), Kit.TRIED_LIGHT)
    end
end

local function mark(bb, cx, cy, r, kind, on_black, color)
    local m = math.floor(r * 0.55)
    local c = color or (on_black and Kit.WHITE or Kit.BLACK)
    local t = math.max(2, math.floor(r * 0.12))
    if kind == "SQ" then
        Kit.border(bb, cx - m, cy - m, m * 2, m * 2, t, c)
    elseif kind == "CR" then
        disc(bb, cx, cy, m, c); disc(bb, cx, cy, m - t, on_black and Kit.BLACK or Kit.WHITE)
    elseif kind == "TR" then
        for i = 0, m * 2 do                               -- an outlined triangle, drawn as three edges
            local y = cy - m + i
            local half = math.floor(i / 2)
            bb:paintRect(cx - half, y, t, t, c); bb:paintRect(cx + half - t + 1, y, t, t, c)
        end
        bb:paintRect(cx - m, cy + m, m * 2, t, c)
    elseif kind == "MA" then
        for i = -m, m do
            bb:paintRect(cx + i, cy + i, t, t, c); bb:paintRect(cx + i, cy - i, t, t, c)
        end
    end
end

-- Stones on ordinary points are the same picture every time: draw one small image (the stone on
-- the board surface with the two grid lines through it) once and copy it, which is much faster
-- than drawing circles for every stone of a 200-move game. Points on the edge of the board have
-- fewer grid lines and are drawn the long way.
local sprites = {}

local function stone_sprite(bb, lay, colour, ink, board_bg, thick)
    local r = lay.r
    -- only two looks exist: normal, and dimmed while a move is being confirmed
    local key = table.concat({ r, colour, ink == Kit.BLACK and "n" or "d", thick,
        math.max(1, math.floor(lay.cell / 22)) }, ":")
    local sp = sprites[key]
    if sp then return sp end
    local ok, Blitbuffer = pcall(require, "ffi/blitbuffer")
    if not ok or not Blitbuffer or not Blitbuffer.new then return nil end
    local size = 2 * r + 3
    local btype = bb.getType and bb:getType() or nil
    local img = btype and Blitbuffer.new(size, size, btype) or Blitbuffer.new(size, size)
    local c = r + 1
    local gw = math.max(1, math.floor(lay.cell / 22))
    img:paintRect(0, 0, size, size, board_bg)
    img:paintRect(c - math.floor(gw / 2), 0, gw, size, ink)
    img:paintRect(0, c - math.floor(gw / 2), size, gw, ink)
    stone(img, c, c, r, colour, ink, thick)
    -- a few of these are enough; drop the oldest when the board size or colours change a lot
    local n = 0
    for _ in pairs(sprites) do n = n + 1 end
    if n > 12 then for k, v in pairs(sprites) do if v.img and v.img.free then v.img:free() end; sprites[k] = nil end end
    sprites[key] = { img = img, c = c, size = size }
    return sprites[key]
end

--[[ opts: show_numbers (bool), sprites (bool: copy stone images, for speed).
     Returns nothing. (x, y) is the top-left of the board area. ]]
function BoardView.paint(bb, x, y, lay, state, opts)
    opts = opts or {}
    local size, cell, r = lay.size, lay.cell, lay.r
    local focus = state.focus
    local ink = focus and Kit.FADE_INK or Kit.BLACK          -- slightly dimmed (80% black) while confirming
    local board_bg = focus and Kit.WHITE or Kit.FADE

    Kit.fill(bb, x, y, lay.width, lay.height, Kit.WHITE)
    -- board surface
    Kit.fill(bb, x + lay.label, y + lay.label, lay.width - lay.label, lay.height - lay.label, board_bg)

    -- grid
    local x0, y0 = BoardView.px(lay, 1, 1)
    local x1, y1 = BoardView.px(lay, size, size)
    local gw = math.max(1, math.floor(cell / 22))
    local cross = state.cross
    local bold = math.max(gw + 3, math.floor(cell / 9))        -- the two lines through a chosen point
    for i = 1, size do
        local px = BoardView.px(lay, i, 1)
        local _, py = BoardView.px(lay, 1, i)
        local w = (i == 1 or i == size) and gw + 1 or gw
        local vw, hw = (cross and cross.col == i) and bold or w, (cross and cross.row == i) and bold or w
        Kit.fill(bb, x + px - math.floor(vw / 2), y + y0, vw, y1 - y0 + 1, ink)
        Kit.fill(bb, x + x0, y + py - math.floor(hw / 2), x1 - x0 + 1, hw, ink)
    end
    for _, s in ipairs(STARS[size] or {}) do
        local sx, sy = BoardView.px(lay, s[1], s[2])
        disc(bb, x + sx, y + sy, math.max(2, math.floor(cell * 0.11)), ink)
    end

    -- coordinates along the top and left edges
    if lay.coords then
        local px = math.max(10, math.floor(lay.label * 0.62))
        for i = 1, size do
            local cx, cy = BoardView.px(lay, i, i)
            local hot_c, hot_r = cross and cross.col == i, cross and cross.row == i       -- the chosen point's own labels, bold
            Kit.text_centered(bb, x + cx, y + lay.label * 0.5, LETTERS:sub(i, i), px, hot_c and Kit.BLACK or (focus and Kit.DARK or Kit.GRAY), hot_c or nil)
            Kit.text_centered(bb, x + lay.label * 0.5, y + cy, tostring(size - i + 1), px, hot_r and Kit.BLACK or (focus and Kit.DARK or Kit.GRAY), hot_r or nil)
        end
    end

    -- territory (scoring)
    for key, owner in pairs(state.territory or {}) do
        local c, rw = key:match("^(%d+),(%d+)$")
        local sx, sy = BoardView.px(lay, tonumber(c), tonumber(rw))
        local m = math.floor(cell * 0.18)
        Kit.fill(bb, x + sx - m, y + sy - m, m * 2, m * 2, owner == "B" and Kit.BLACK or Kit.WHITE)
        if owner == "W" then Kit.border(bb, x + sx - m, y + sy - m, m * 2, m * 2, 2, Kit.BLACK) end
    end

    -- stones
    local territory_here = state.territory
    local thick = math.max(2, math.floor(r * 0.12))
    for row = 1, size do
        local line = state.board[row]
        for col = 1, size do
            local c = line and line[col]
            if c then
                local sx, sy = BoardView.px(lay, col, row)
                local dead = state.dead and state.dead[col .. "," .. row]
                local tried = state.tried and state.tried[col .. "," .. row]
                local drawn = false
                if tried then tried_stone(bb, x + sx, y + sy, r, c, thick); drawn = true end
                if not drawn and opts.sprites and not dead and col > 1 and col < size and row > 1 and row < size
                   and (not territory_here or not territory_here[col .. "," .. row]) then
                    local sp = stone_sprite(bb, lay, c, ink, board_bg, thick)
                    if sp then
                        bb:blitFrom(sp.img, x + sx - sp.c, y + sy - sp.c, 0, 0, sp.size, sp.size)
                        drawn = true
                    end
                end
                if not drawn then stone(bb, x + sx, y + sy, r, c, dead and Kit.MID or ink, thick) end
                if dead then                                    -- X over a dead stone
                    mark(bb, x + sx, y + sy, r, "MA", c == "B", Kit.BLACK)
                end
                local n = opts.show_numbers and state.numbers and state.numbers[col .. "," .. row]
                if n then
                    Kit.text_centered(bb, x + sx, y + sy, tostring(n), math.floor(r * (n > 99 and 0.8 or 1.0)),
                        c == "B" and Kit.WHITE or Kit.BLACK)
                end
            end
        end
    end

    -- the pending move at full strength
    if focus then
        local sx, sy = BoardView.px(lay, focus.col, focus.row)
        disc(bb, x + sx, y + sy, r + math.max(4, math.floor(r * 0.14)), Kit.BLACK)       -- an outer ring for emphasis
        disc(bb, x + sx, y + sy, r + 1, Kit.WHITE)
        stone(bb, x + sx, y + sy, r, focus.color, Kit.BLACK, math.max(4, math.floor(r * 0.24)))
        return
    end

    -- a move chosen but not yet confirmed: the stone with a ring around it
    local pend = state.pending
    if pend then
        local sx, sy = BoardView.px(lay, pend.col, pend.row)
        disc(bb, x + sx, y + sy, r + math.max(4, math.floor(r * 0.14)), Kit.BLACK)
        disc(bb, x + sx, y + sy, r + 1, Kit.WHITE)
        stone(bb, x + sx, y + sy, r, pend.color, Kit.BLACK, thick)
    end

    -- last move: a clear ring on the stone (white ring on black, black ring on white)
    local last = state.last
    if last and last.col then
        local sx, sy = BoardView.px(lay, last.col, last.row)
        local ring_r = math.max(5, math.floor(r * 0.58))
        local ring_w = math.max(4, math.floor(r * 0.16))
        local fill = last.color == "B" and Kit.BLACK or Kit.WHITE
        local line = last.color == "B" and Kit.WHITE or Kit.BLACK
        if state.tried and state.tried[last.col .. "," .. last.row] then
            fill = last.color == "B" and Kit.TRIED_DARK or Kit.TRIED_LIGHT
        end
        disc(bb, x + sx, y + sy, ring_r, line)
        disc(bb, x + sx, y + sy, ring_r - ring_w, fill)
    end

    -- SGF marks
    for _, m in ipairs(state.marks or {}) do
        local sx, sy = BoardView.px(lay, m.col, m.row)
        local on = state.board[m.row] and state.board[m.row][m.col]
        if m.kind == "LB" then
            if not on then Kit.fill(bb, x + sx - r, y + sy - r, r * 2, r * 2, Kit.FADE) end
            Kit.text_centered(bb, x + sx, y + sy, m.text or "", math.floor(r * 1.1), on == "B" and Kit.WHITE or Kit.BLACK, true)
        else
            mark(bb, x + sx, y + sy, r, m.kind, on == "B")
        end
    end

    -- engine candidates and variation choices: a lettered disc
    local function letter(c, played)
        local sx, sy = BoardView.px(lay, c.col, c.row)
        if c.hint then                                      -- an engine's better move: a letter in a square, nothing like a stone
            local h = math.floor(r * 0.8)
            Kit.fill(bb, x + sx - h, y + sy - h, h * 2, h * 2, board_bg)
            Kit.border(bb, x + sx - h, y + sy - h, h * 2, h * 2, math.max(3, math.floor(r * 0.14)), Kit.BLACK)
            Kit.text_centered(bb, x + sx, y + sy, c.label or "?", math.floor(r * 1.2), Kit.BLACK, true)
            return
        end
        if c.grey then                                      -- a variation to step into: its letter alone, the grid cleared behind it
            disc(bb, x + sx, y + sy, math.floor(r * 0.85), board_bg)
            Kit.text_centered(bb, x + sx, y + sy, c.label or "?", math.floor(r * 1.5), Kit.BLACK, true)
            return
        end
        disc(bb, x + sx, y + sy, r, Kit.BLACK)
        disc(bb, x + sx, y + sy, r - 3, played and Kit.LIGHT or Kit.WHITE)
        Kit.text_centered(bb, x + sx, y + sy, c.label or "?", math.floor(r * 1.15), Kit.BLACK, true)
    end
    for _, c in ipairs(state.variations or {}) do if c.col then letter(c) end end
    for _, c in ipairs(state.candidates or {}) do if c.col then letter(c, c.played) end end
end

return BoardView

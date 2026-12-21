--[[
    goreader/ui/icons.lua - small black-and-white pictures drawn from rectangles and
    discs, for the tiles of the home screens (no image files to install or load).

        Icons.draw(bb, "gear", x, y, size, bg)      -- (x, y) top-left of a size x size box
        Icons.NAMES                                  -- the pictures there are

    `bg` is the colour behind the picture (for the parts drawn by "erasing").
--]]

local Kit = require("goreader.ui.kit")

local Icons = {}

-- a thick line as a run of small squares
local function line(bb, x1, y1, x2, y2, w, c)
    local dx, dy = x2 - x1, y2 - y1
    local steps = math.max(math.abs(dx), math.abs(dy), 1)
    local half = w / 2
    for i = 0, steps do
        local x, y = x1 + dx * i / steps, y1 + dy * i / steps
        bb:paintRect(math.floor(x - half), math.floor(y - half), math.ceil(w), math.ceil(w), c)
    end
end

local function ring(bb, cx, cy, r, w, c, bg)
    bb:paintCircle(math.floor(cx), math.floor(cy), math.floor(r), c)
    if r - w > 0 then bb:paintCircle(math.floor(cx), math.floor(cy), math.floor(r - w), bg) end
end

local PICTURES = {}

PICTURES.gear = function(d)
    local bb, u, w, bg = d.bb, d.u, d.w, d.bg
    for k = 0, 7 do
        local a = k * math.pi / 4
        bb:paintCircle(math.floor(u(50 + 36 * math.cos(a))), math.floor(u(50 + 36 * math.sin(a), true)), math.floor(u(9, nil, true)), Kit.BLACK)
    end
    bb:paintCircle(math.floor(u(50)), math.floor(u(50, true)), math.floor(u(32, nil, true)), Kit.BLACK)
    bb:paintCircle(math.floor(u(50)), math.floor(u(50, true)), math.floor(u(13, nil, true)), bg)
end

PICTURES.play = function(d)        -- a small board with a black and a white stone
    local bb, u, w, bg = d.bb, d.u, d.w, d.bg
    Kit.border(bb, u(8), u(8, true), u(84, nil, true), u(84, nil, true), w, Kit.BLACK)
    for _, v in ipairs({ 36, 64 }) do
        bb:paintRect(math.floor(u(8)), math.floor(u(v, true)), math.floor(u(84, nil, true)), math.max(1, math.floor(w / 2)), Kit.BLACK)
        bb:paintRect(math.floor(u(v)), math.floor(u(8, true)), math.max(1, math.floor(w / 2)), math.floor(u(84, nil, true)), Kit.BLACK)
    end
    bb:paintCircle(math.floor(u(36)), math.floor(u(36, true)), math.floor(u(15, nil, true)), Kit.BLACK)
    ring(bb, u(64), u(64, true), u(15, nil, true), w, Kit.BLACK, Kit.WHITE)
end

PICTURES.ogs = function(d)         -- a globe
    local bb, u, w, bg = d.bb, d.u, d.w, d.bg
    ring(bb, u(50), u(50, true), u(42, nil, true), w, Kit.BLACK, bg)
    ring(bb, u(50), u(50, true), u(20, nil, true), math.max(2, math.floor(w / 2)), Kit.BLACK, bg)
    bb:paintRect(math.floor(u(8)), math.floor(u(50, true)) - 1, math.floor(u(84, nil, true)), math.max(2, math.floor(w / 2)), Kit.BLACK)
    bb:paintRect(math.floor(u(50)) - 1, math.floor(u(8, true)), math.max(2, math.floor(w / 2)), math.floor(u(84, nil, true)), Kit.BLACK)
end

PICTURES.mail = function(d)        -- an envelope (games by post)
    local bb, u, w = d.bb, d.u, d.w
    Kit.border(bb, u(8), u(22, true), u(84, nil, true), u(58, nil, true), w, Kit.BLACK)
    line(bb, u(8), u(24, true), u(50), u(56, true), w, Kit.BLACK)
    line(bb, u(92), u(24, true), u(50), u(56, true), w, Kit.BLACK)
end

PICTURES.document = function(d)    -- a saved game
    local bb, u, w = d.bb, d.u, d.w
    Kit.border(bb, u(22), u(8, true), u(56, nil, true), u(84, nil, true), w, Kit.BLACK)
    for i = 0, 3 do
        bb:paintRect(math.floor(u(32)), math.floor(u(48 + i * 11, true)), math.floor(u(36, nil, true)), math.max(2, math.floor(w / 2)), Kit.BLACK)
    end
    bb:paintCircle(math.floor(u(50)), math.floor(u(27, true)), math.floor(u(10, nil, true)), Kit.BLACK)
end

-- KIFU (Elipsa only, so not among NAMES): a close-up of a game, as a book's diagram shows it: five stones on the crossings of a
-- few fine lines (no frame), numbered in the order they were played (black ones with white numbers, white ones with black)
local DIGITS = {
    ["1"] = { "010", "110", "010", "010", "111" },
    ["2"] = { "111", "001", "111", "100", "111" },
    ["3"] = { "111", "001", "111", "001", "111" },
    ["4"] = { "101", "101", "111", "001", "001" },
    ["5"] = { "111", "100", "111", "001", "111" },
}
-- The window is a piece of the bundled pro game (gobook.koplugin/sgf/ear-reddening-1846.sgf, Shusaku against Gennan Inseki): a corner
-- area of five lines each way after move 47, the last five moves numbered 1 to 5 and the other stones as they were
local KIFU_ROWS = { "BBBWW", ".5.BB", "..34.", "..12W", "....." }
local KIFU_COLOUR = { ["1"] = "B", ["2"] = "W", ["3"] = "B", ["4"] = "W", ["5"] = "B" }
PICTURES.kifu = function(d)
    local bb, u = d.bb, d.u
    local size = u(100, nil, true)
    local thin = math.max(1, math.floor(size / 75))                 -- fine lines, as a book's diagram has them, running to the edge: no frame
    local gap, first = 20.5, 9.5
    for k = 0, 4 do
        local v = first + k * gap
        bb:paintRect(math.floor(u(0)), math.floor(u(v, true)) - math.floor(thin / 2), math.floor(size), thin, Kit.BLACK)
        bb:paintRect(math.floor(u(v)) - math.floor(thin / 2), math.floor(u(0, true)), thin, math.floor(size), Kit.BLACK)
    end
    local cell = math.max(1, math.floor(u(1.9, nil, true)))
    local r = u(9, nil, true)
    local edge = math.max(2, math.floor(thin * 1.5))               -- a white stone is a thin ring
    for row, line in ipairs(KIFU_ROWS) do
        for col = 1, #line do
            local ch = line:sub(col, col)
            if ch ~= "." then
                local cx, cy = u(first + (col - 1) * gap), u(first + (row - 1) * gap, true)
                local colour = KIFU_COLOUR[ch] or ch                -- a digit is a numbered move, a letter a stone with no number
                local black = colour == "B"
                bb:paintCircle(math.floor(cx), math.floor(cy), math.floor(r), Kit.BLACK)
                if not black then bb:paintCircle(math.floor(cx), math.floor(cy), math.floor(r - edge), Kit.WHITE) end
                if DIGITS[ch] then
                    local x0, y0 = math.floor(cx - cell * 1.5), math.floor(cy - cell * 2.5)
                    for ry, bits in ipairs(DIGITS[ch]) do
                        for rx = 1, 3 do
                            if bits:sub(rx, rx) == "1" then
                                bb:paintRect(x0 + (rx - 1) * cell, y0 + (ry - 1) * cell, cell, cell, black and Kit.WHITE or Kit.BLACK)
                            end
                        end
                    end
                end
            end
        end
    end
end

-- An open book with a Go diagram, in grey, on its left page (Elipsa only, so not among NAMES): the Go book corner, in Settings and on the page.
-- The pages are drawn with curved lines: the outer edges of the pages rise from the spine, fanned pages show above them, a ribbon hangs below.
PICTURES.gobook = function(d)
    local bb, u = d.bb, d.u
    local size = u(100, nil, true)
    local ow = math.max(2, math.floor(size * 0.035))                       -- the outline
    local fine = math.max(1, math.floor(size * 0.012))                     -- the fine lines of the diagram
    local function px(x, y) return u(x), u(y, true) end
    local function curve(x0, y0, cx, cy, x1, y1, wd, c)                    -- a quadratic curve as a run of short lines
        local steps = 28
        local lx, ly = px(x0, y0)
        for k = 1, steps do
            local t = k / steps
            local x = (1 - t) ^ 2 * x0 + 2 * (1 - t) * t * cx + t ^ 2 * x1
            local y = (1 - t) ^ 2 * y0 + 2 * (1 - t) * t * cy + t ^ 2 * y1
            local nx, ny = px(x, y)
            line(bb, lx, ly, nx, ny, wd, c)
            lx, ly = nx, ny
        end
    end
    local function seg(x0, y0, x1, y1, wd, c) local ax, ay = px(x0, y0); local bx, by = px(x1, y1); line(bb, ax, ay, bx, by, wd, c) end
    for _, m in ipairs({ -1, 1 }) do                                       -- m = -1: the left page, 1: the right
        local function X(x) return 50 + m * x end
        curve(X(0), 36, X(22), 26, X(42), 22, ow, Kit.BLACK)               -- the top of the page rises toward the outside
        seg(X(42), 22, X(42), 66, ow, Kit.BLACK)                           -- the outer edge
        curve(X(42), 66, X(22), 64, X(0), 78, ow, Kit.BLACK)               -- the foot of the page dips to the spine
        curve(X(36), 16, X(20), 12, X(3), 27, ow, Kit.BLACK)               -- a fanned page above
        seg(X(36), 16, X(36), 23, ow, Kit.BLACK)
        curve(X(44), 72, X(24), 72, X(0), 88, ow, Kit.BLACK)               -- the cover under the page, meeting at the spine
    end
    seg(50, 36, 50, 78, ow, Kit.BLACK)                                     -- the spine
    local rx, ry = px(60, 82)                                              -- the ribbon
    bb:paintRect(math.floor(rx), math.floor(ry), math.max(2, math.floor(u(6, nil, true))), math.floor(u(14, nil, true)), Kit.BLACK)
    for _, y in ipairs({ 40, 49, 58 }) do seg(58, y, 88, y - 5, fine, Kit.MID) end    -- lines of text on the right page, rising with it
    -- the diagram, all in grey: a panel, fine lines, a dark stone and rings
    local ax, ay = px(13, 38)
    bb:paintRect(math.floor(ax), math.floor(ay), math.floor(u(31, nil, true)), math.floor(u(27, nil, true)), Kit.LIGHT)
    for _, v in ipairs({ 45, 52, 59 }) do seg(13, v, 44, v, fine, Kit.GRAY) end
    for _, v in ipairs({ 21, 28.5, 36 }) do seg(v, 38, v, 65, fine, Kit.GRAY) end
    local function stone(x, y, dark)
        local cx, cy = px(x, y)
        local r = math.max(2, math.floor(u(4.2, nil, true)))
        bb:paintCircle(math.floor(cx), math.floor(cy), r, Kit.GRAY)
        bb:paintCircle(math.floor(cx), math.floor(cy), math.max(1, r - fine), dark and Kit.DARK or Kit.WHITE)
    end
    stone(28.5, 52, true); stone(36, 52, false); stone(28.5, 59, false); stone(21, 59, true)
end

-- A doorway with an arrow going out of it (Elipsa only, so not among NAMES): Exit book, in the menu over a Go book's page
PICTURES.exit = function(d)
    local bb, u, w = d.bb, d.u, d.w
    local function R(x, y, wd, ht) bb:paintRect(math.floor(u(x)), math.floor(u(y, true)), math.max(1, math.floor(u(wd, nil, true))), math.max(1, math.floor(u(ht, nil, true))), Kit.BLACK) end
    R(10, 12, 6, 76); R(10, 12, 46, 6); R(10, 82, 46, 6); R(50, 12, 6, 24); R(50, 64, 6, 24)      -- the doorway, open at the right
    line(bb, u(32), u(50, true), u(90), u(50, true), w * 1.3, Kit.BLACK)                           -- the arrow out of it
    line(bb, u(90), u(50, true), u(68), u(28, true), w * 1.3, Kit.BLACK)
    line(bb, u(90), u(50, true), u(68), u(72, true), w * 1.3, Kit.BLACK)
end

-- ---- Candidates for the Go books picture (samples to choose from; the ones not chosen are removed) ----------------------------------------
local function go_tools(d)
    local bb, u, w = d.bb, d.u, d.w
    local size = u(100, nil, true)
    local T = { bb = bb, u = u, w = w, ow = math.max(2, math.floor(size * 0.035)), fine = math.max(1, math.floor(size * 0.012)) }
    function T.px(x, y) return u(x), u(y, true) end
    function T.seg(x0, y0, x1, y1, wd, c) line(bb, u(x0), u(y0, true), u(x1), u(y1, true), wd or T.ow, c or Kit.BLACK) end
    function T.curve(x0, y0, cx, cy, x1, y1, wd, c)
        local lx, ly = u(x0), u(y0, true)
        for k = 1, 28 do
            local t = k / 28
            local x = (1 - t) ^ 2 * x0 + 2 * (1 - t) * t * cx + t ^ 2 * x1
            local y = (1 - t) ^ 2 * y0 + 2 * (1 - t) * t * cy + t ^ 2 * y1
            local nx, ny = u(x), u(y, true)
            line(bb, lx, ly, nx, ny, wd or T.ow, c or Kit.BLACK)
            lx, ly = nx, ny
        end
    end
    function T.R(x, y, wd, ht, c) bb:paintRect(math.floor(u(x)), math.floor(u(y, true)), math.max(1, math.floor(u(wd, nil, true))), math.max(1, math.floor(u(ht, nil, true))), c or Kit.BLACK) end
    function T.ring(x, y, r, wd, fill) ring(bb, u(x), u(y, true), u(r, nil, true), wd or T.ow, Kit.BLACK, fill or Kit.WHITE) end
    -- a Go diagram in grey: a panel, fine lines, stones { x, y, "B"|"W", "digit"? } (positions in the icon's units)
    function T.diagram(x, y, wd, ht, cols, rows, stones, digits)
        T.R(x, y, wd, ht, Kit.LIGHT)
        local gx, gy = wd / (cols + 1), ht / (rows + 1)
        for r = 1, rows do T.R(x, y + r * gy, wd, 0.1, Kit.GRAY); bb:paintRect(math.floor(u(x)), math.floor(u(y + r * gy, true)), math.floor(u(wd, nil, true)), T.fine, Kit.GRAY) end
        for c = 1, cols do bb:paintRect(math.floor(u(x + c * gx)), math.floor(u(y, true)), T.fine, math.floor(u(ht, nil, true)), Kit.GRAY) end
        local r = math.max(2, math.floor(math.min(u(gx, nil, true), u(gy, nil, true)) * 0.46))
        for _, st in ipairs(stones or {}) do
            local cx, cy = u(x + st[1] * gx), u(y + st[2] * gy, true)
            bb:paintCircle(math.floor(cx), math.floor(cy), r, Kit.GRAY)
            bb:paintCircle(math.floor(cx), math.floor(cy), math.max(1, r - T.fine), st[3] == "B" and Kit.DARK or Kit.WHITE)
            if digits and st[4] and DIGITS[st[4]] then
                local cell = math.max(1, math.floor(r * 0.3))
                local x0, y0 = math.floor(cx - cell * 1.5), math.floor(cy - cell * 2.5)
                for ry, bits in ipairs(DIGITS[st[4]]) do for rx = 1, 3 do
                    if bits:sub(rx, rx) == "1" then bb:paintRect(x0 + (rx - 1) * cell, y0 + (ry - 1) * cell, cell, cell, st[3] == "B" and Kit.WHITE or Kit.DARK) end
                end end
            end
        end
    end
    return T
end
local STONES = { { 2, 2, "B" }, { 3, 2, "W" }, { 2, 3, "W" }, { 1, 3, "B" } }

-- A: the open book as it is now (curved pages, grey diagram on the left page)
PICTURES.gobook_a = function(d) PICTURES.gobook(d) end

-- B: an open book, plainer: two curved pages, the diagram large on the right page, lines of text on the left
PICTURES.gobook_b = function(d)
    local t = go_tools(d)
    for _, m in ipairs({ -1, 1 }) do
        local function X(x) return 50 + m * x end
        t.curve(X(0), 30, X(22), 20, X(46), 24, t.ow); t.seg(X(46), 24, X(46), 78, t.ow); t.curve(X(46), 78, X(22), 72, X(0), 84, t.ow)
    end
    t.seg(50, 30, 50, 84, t.ow)
    for _, y in ipairs({ 38, 48, 58, 68 }) do t.seg(13, y, 42, y - 3, t.fine, Kit.MID) end
    t.diagram(56, 34, 33, 38, 4, 4, { { 2, 2, "B" }, { 3, 2, "W" }, { 2, 3, "W" }, { 1, 3, "B" } })
end

-- C: a closed book seen from the front, the diagram on its cover
PICTURES.gobook_c = function(d)
    local t = go_tools(d)
    t.R(18, 10, 62, 80, Kit.WHITE); Kit.border(d.bb, d.u(18), d.u(10, true), d.u(62, nil, true), d.u(80, nil, true), t.ow, Kit.BLACK)
    t.R(18, 10, 9, 80, Kit.BLACK)                                                     -- the spine
    t.seg(84, 16, 84, 94, t.ow); t.seg(80, 94, 84, 94, t.ow); t.seg(88, 20, 88, 96, t.fine * 2); t.seg(24, 94, 88, 96, t.fine * 2)   -- the pages
    t.diagram(33, 20, 39, 40, 4, 4, STONES)
    t.R(35, 68, 36, 4, Kit.GRAY); t.R(35, 78, 24, 4, Kit.MID)                        -- the title
end

-- D: a scroll laid out flat, a roll at each end, the diagram on the sheet
PICTURES.gobook_d = function(d)
    local t = go_tools(d)
    t.curve(12, 27, 50, 19, 88, 27, t.ow); t.curve(12, 77, 50, 85, 88, 77, t.ow)           -- the sheet's edges, bowed
    for _, x in ipairs({ 8, 92 }) do                                                    -- the rolls
        t.R(x - 6, 19, 12, 66, Kit.WHITE)
        Kit.border(d.bb, d.u(x - 6), d.u(19, true), d.u(12, nil, true), d.u(66, nil, true), t.ow, Kit.BLACK)
        t.ring(x, 19, 6, t.ow); t.ring(x, 85, 6, t.ow)
    end
    t.diagram(22, 32, 56, 40, 6, 4, { { 2, 2, "B" }, { 3, 2, "W" }, { 2, 3, "W" }, { 1, 3, "B" } })
end

-- E: a hanging scroll, upright: a roller at the top and the bottom, a cord, the diagram on the sheet
PICTURES.gobook_e = function(d)
    local t = go_tools(d)
    t.curve(40, 12, 50, -2, 60, 12, t.fine * 2)                                           -- the cord
    t.R(26, 12, 48, 7, Kit.BLACK); t.R(26, 84, 48, 7, Kit.BLACK)                             -- the rollers
    for _, y in ipairs({ 15.5, 87.5 }) do t.ring(22, y, 4.5, t.ow, Kit.WHITE); t.ring(78, y, 4.5, t.ow, Kit.WHITE) end
    t.seg(31, 19, 31, 84, t.ow); t.seg(69, 19, 69, 84, t.ow)
    t.diagram(36, 26, 28, 30, 3, 3, { { 2, 2, "B" }, { 3, 2, "W" }, { 1, 3, "W" } })
    for _, y in ipairs({ 64, 71, 78 }) do t.seg(38, y, 62, y, t.fine, Kit.MID) end
end

-- F: the classic scroll: a sheet whose top left and bottom right ends curl over
PICTURES.gobook_f = function(d)
    local t = go_tools(d)
    t.seg(30, 30, 30, 70, t.ow); t.seg(76, 24, 76, 64, t.ow)
    t.curve(30, 70, 40, 84, 52, 76, t.ow); t.curve(52, 76, 60, 70, 76, 64, t.ow)
    t.ring(24, 24, 10, t.ow); t.ring(24, 24, 4, t.ow)                                      -- the top roll
    t.seg(24, 14, 70, 14, t.ow); t.curve(70, 14, 82, 14, 76, 24, t.ow)
    t.ring(82, 76, 10, t.ow); t.ring(82, 76, 4, t.ow)                                      -- the bottom roll
    t.diagram(36, 30, 34, 30, 3, 3, STONES)
end

-- G: a flat scroll with the first moves of a game numbered, like a kifu
PICTURES.gobook_g = function(d)
    local t = go_tools(d)
    t.curve(12, 27, 50, 19, 88, 27, t.ow); t.curve(12, 77, 50, 85, 88, 77, t.ow)
    for _, x in ipairs({ 8, 92 }) do
        t.R(x - 6, 19, 12, 66, Kit.WHITE)
        Kit.border(d.bb, d.u(x - 6), d.u(19, true), d.u(12, nil, true), d.u(66, nil, true), t.ow, Kit.BLACK)
        t.ring(x, 19, 6, t.ow); t.ring(x, 85, 6, t.ow)
    end
    t.diagram(22, 32, 56, 40, 6, 4, { { 2, 2, "B", "1" }, { 3, 2, "W", "2" }, { 3, 3, "B", "3" }, { 4, 2, "W", "4" }, { 4, 3, "B", "5" } }, true)
end

-- H: a rolled scroll tied with a band, the sheet with its diagram showing above it
PICTURES.gobook_h = function(d)
    local t = go_tools(d)
    t.R(24, 10, 52, 42, Kit.WHITE); Kit.border(d.bb, d.u(24), d.u(10, true), d.u(52, nil, true), d.u(42, nil, true), t.ow, Kit.BLACK)   -- the sheet
    t.diagram(31, 15, 38, 30, 4, 3, { { 2, 2, "B" }, { 3, 2, "W" }, { 2, 3, "W" } })
    t.R(14, 48, 72, 32, Kit.WHITE); Kit.border(d.bb, d.u(14), d.u(48, true), d.u(72, nil, true), d.u(32, nil, true), t.ow, Kit.BLACK)   -- the roll
    t.ring(14, 64, 16, t.ow); t.ring(14, 64, 7, t.ow)                                      -- its two ends
    t.ring(86, 64, 16, t.ow); t.ring(86, 64, 7, t.ow)
    t.R(46, 48, 7, 32, Kit.BLACK)                                                           -- the band
end

-- ---- Variations on C (a closed book with the diagram on its cover) ----------------------------------------------------------------------------
local function cover(t, d, x, y, w, h, spine)                    -- a cover: white, framed, with a black spine strip on the left when asked
    t.R(x, y, w, h, Kit.WHITE)
    Kit.border(d.bb, d.u(x), d.u(y, true), d.u(w, nil, true), d.u(h, nil, true), t.ow, Kit.BLACK)
    if spine then t.R(x, y, spine, h, Kit.BLACK) end
end

-- C1: a thicker book, three-quarter view: the cover, the block of pages on the right (lines) and under it, a bigger diagram
PICTURES.gobook_c1 = function(d)
    local t = go_tools(d)
    t.seg(80, 12, 90, 18, t.ow); t.seg(90, 18, 90, 90, t.ow); t.seg(90, 90, 80, 92, t.ow)         -- the pages seen from the side
    for _, y in ipairs({ 28, 38, 48, 58, 68, 78 }) do t.seg(82, y, 89, y + 1, t.fine, Kit.GRAY) end
    cover(t, d, 14, 12, 66, 80, 8)
    t.diagram(28, 22, 46, 46, 4, 4, STONES)
    t.R(30, 76, 40, 4, Kit.GRAY)
end

-- C2: the cover with a label: the diagram in a frame, the title lines under it, round-cornered
PICTURES.gobook_c2 = function(d)
    local t = go_tools(d)
    cover(t, d, 18, 8, 64, 84, 0)
    t.R(18, 8, 6, 84, Kit.BLACK)
    t.R(32, 18, 44, 46, Kit.WHITE); Kit.border(d.bb, d.u(32), d.u(18, true), d.u(44, nil, true), d.u(46, nil, true), t.ow, Kit.BLACK)
    t.diagram(35, 21, 38, 40, 4, 4, STONES)
    t.R(36, 72, 36, 5, Kit.DARK); t.R(42, 82, 24, 3, Kit.MID)
end

-- C3: a bookmark ribbon hanging out from the bottom, the diagram big on the cover
PICTURES.gobook_c3 = function(d)
    local t = go_tools(d)
    cover(t, d, 16, 8, 68, 78, 9)
    t.diagram(30, 18, 46, 50, 5, 5, { { 2, 2, "B" }, { 3, 2, "W" }, { 2, 3, "W" }, { 1, 3, "B" }, { 4, 4, "B" } })
    t.R(62, 86, 8, 12, Kit.BLACK)                                                                    -- the ribbon
    t.seg(62, 98, 66, 93, t.ow, Kit.WHITE); t.seg(70, 98, 66, 93, t.ow, Kit.WHITE)
end

-- C4: a strap round the book, a diagram on the cover above it
PICTURES.gobook_c4 = function(d)
    local t = go_tools(d)
    cover(t, d, 16, 10, 68, 80, 8)
    t.diagram(30, 18, 46, 38, 5, 4, STONES)
    t.R(16, 64, 68, 8, Kit.DARK)                                                                      -- the strap
    t.R(54, 62, 12, 12, Kit.WHITE); Kit.border(d.bb, d.u(54), d.u(62, true), d.u(12, nil, true), d.u(12, nil, true), t.ow, Kit.BLACK)   -- its buckle
    t.R(30, 78, 40, 4, Kit.GRAY)
end

-- C5: two books, the thin one with the diagram lying on a thick one
PICTURES.gobook_c5 = function(d)
    local t = go_tools(d)
    t.R(8, 62, 84, 28, Kit.WHITE); Kit.border(d.bb, d.u(8), d.u(62, true), d.u(84, nil, true), d.u(28, nil, true), t.ow, Kit.BLACK)
    t.R(8, 62, 8, 28, Kit.BLACK)
    for _, y in ipairs({ 70, 78 }) do t.seg(22, y, 88, y, t.fine, Kit.GRAY) end
    cover(t, d, 20, 10, 56, 50, 0)
    t.R(20, 10, 7, 50, Kit.BLACK)
    t.diagram(32, 17, 38, 36, 4, 4, STONES)
end

-- C6: Japanese stitched binding: the stitches run down the left edge, the diagram in a labelled panel
PICTURES.gobook_c6 = function(d)
    local t = go_tools(d)
    cover(t, d, 16, 8, 68, 84, 0)
    t.seg(26, 8, 26, 92, t.fine * 2, Kit.BLACK)
    for k = 0, 7 do t.R(21, 16 + k * 10, 10, 3, Kit.BLACK) end                                      -- the stitches
    t.diagram(38, 16, 38, 44, 4, 5, STONES)
    t.R(42, 68, 30, 4, Kit.DARK); t.R(42, 77, 22, 4, Kit.MID)
end

-- C7: a book standing, a little tilted: the cover slanted with its spine and its page edges
PICTURES.gobook_c7 = function(d)
    local t = go_tools(d)
    t.seg(24, 12, 78, 8, t.ow); t.seg(78, 8, 78, 86, t.ow); t.seg(78, 86, 24, 90, t.ow); t.seg(24, 90, 24, 12, t.ow)     -- the cover
    t.seg(24, 12, 16, 16, t.ow); t.seg(16, 16, 16, 94, t.ow); t.seg(16, 94, 24, 90, t.ow)                                 -- the spine
    t.R(16, 18, 8, 74, Kit.BLACK)
    for _, y in ipairs({ 30, 44, 58, 72 }) do t.seg(16, y, 24, y - 3, t.fine * 2, Kit.WHITE) end
    t.diagram(32, 18, 38, 46, 4, 4, STONES)
    t.R(34, 72, 34, 4, Kit.GRAY)
end

-- The Go books picture (C and C3 together): a closed book, a black spine, the pages showing on the right and below, a big grey diagram on the
-- cover with two lines of title under it, and a ribbon hanging from the bottom
PICTURES.gobooks = function(d)
    local t = go_tools(d)
    local bb, u = d.bb, d.u
    t.seg(83, 8, 83, 79, t.ow); t.seg(24, 79, 83, 79, t.ow)                                         -- the pages: a line on the right, one underneath (inset from the left)
    cover(t, d, 14, 4, 66, 72, 9)
    -- the diagram: fine grey lines on the white cover (no panel), the stones large
    local xs, ys = { 33, 44, 55, 66 }, { 18, 29, 40, 51, 62 }
    for _, x in ipairs(xs) do t.seg(x, 10, x, 68, t.fine, Kit.GRAY) end
    for _, y in ipairs(ys) do t.seg(27, y, 72, y, t.fine, Kit.GRAY) end
    local r = math.floor(u(5.2, nil, true))
    for _, st in ipairs({ { 44, 29, "B" }, { 55, 29, "W" }, { 44, 40, "W" }, { 33, 40, "B" }, { 55, 40, "B" } }) do
        local cx, cy = math.floor(u(st[1])), math.floor(u(st[2], true))
        bb:paintCircle(cx, cy, r, Kit.GRAY)
        bb:paintCircle(cx, cy, math.max(1, r - t.fine), st[3] == "B" and Kit.DARK or Kit.WHITE)
    end
    t.R(56, 79, 11, 20, Kit.BLACK)                                                                  -- the ribbon, hanging below the book
    for k = 0, 8 do t.R(61.5 - k * 1.35 / 2, 90 + k, k * 1.35, 1.8, Kit.WHITE) end                  -- with a swallow-tail notch
end

-- Three dots in a circle (Elipsa only): the Settings page of everything that is not about playing
PICTURES.more = function(d)
    local bb, u, w, bg = d.bb, d.u, d.w, d.bg
    ring(bb, u(50), u(50, true), u(42, nil, true), w, Kit.BLACK, bg)
    for _, x in ipairs({ 29, 50, 71 }) do bb:paintCircle(math.floor(u(x)), math.floor(u(50, true)), math.floor(u(6.5, nil, true)), Kit.BLACK) end
end

PICTURES.book = function(d)
    local bb, u, w = d.bb, d.u, d.w
    Kit.border(bb, u(8), u(18, true), u(42, nil, true), u(64, nil, true), w, Kit.BLACK)
    Kit.border(bb, u(50), u(18, true), u(42, nil, true), u(64, nil, true), w, Kit.BLACK)
    for i = 0, 2 do
        bb:paintRect(math.floor(u(16)), math.floor(u(34 + i * 12, true)), math.floor(u(26, nil, true)), math.max(2, math.floor(w / 2)), Kit.BLACK)
        bb:paintRect(math.floor(u(58)), math.floor(u(34 + i * 12, true)), math.floor(u(26, nil, true)), math.max(2, math.floor(w / 2)), Kit.BLACK)
    end
end

PICTURES.corner = function(d)      -- the corner of a board with a joseki
    local bb, u, w = d.bb, d.u, d.w
    for _, v in ipairs({ 14, 38, 62 }) do
        bb:paintRect(math.floor(u(14)), math.floor(u(v, true)), math.floor(u(78, nil, true)), math.max(2, math.floor(w / 2)), Kit.BLACK)
        bb:paintRect(math.floor(u(v + 14)), math.floor(u(14, true)), math.max(2, math.floor(w / 2)), math.floor(u(78, nil, true)), Kit.BLACK)
    end
    bb:paintRect(math.floor(u(14)), math.floor(u(14, true)), math.floor(u(78, nil, true)), w, Kit.BLACK)
    bb:paintRect(math.floor(u(14)), math.floor(u(14, true)), w, math.floor(u(78, nil, true)), Kit.BLACK)
    bb:paintCircle(math.floor(u(52)), math.floor(u(38, true)), math.floor(u(13, nil, true)), Kit.BLACK)
    ring(bb, u(76), u(62, true), u(13, nil, true), w, Kit.BLACK, Kit.WHITE)
end

PICTURES.puzzle = function(d)      -- a stone with a question mark
    local bb, u = d.bb, d.u
    bb:paintCircle(math.floor(u(50)), math.floor(u(50, true)), math.floor(u(44, nil, true)), Kit.BLACK)
    Kit.text_centered(bb, u(50), u(50, true), "?", math.floor(u(64, nil, true)), Kit.WHITE, true)
end

PICTURES.wifi = function(d)
    local bb, u, w = d.bb, d.u, d.w
    local ink = d.fg or Kit.BLACK                          -- black, or the light gray of "off"
    local cx, cy = u(50), u(84, true)
    for _, r in ipairs({ 46, 31, 16 }) do                   -- three arcs above the dot
        local prev
        for deg = -145, -35, 5 do
            local a = math.rad(deg)
            local x, y = cx + u(r, nil, true) * math.cos(a), cy + u(r, nil, true) * math.sin(a)
            if prev then line(bb, prev[1], prev[2], x, y, math.max(3, w), ink) end
            prev = { x, y }
        end
    end
    bb:paintCircle(math.floor(cx), math.floor(cy), math.floor(u(7, nil, true)), ink)
end

-- The LocalSend mark: a dashed ring round a solid disc (Elipsa only: not among NAMES, so the Forma's pictures stay as they were)
PICTURES.localsend = function(d)
    local bb, u, w = d.bb, d.u, d.w
    local ink = d.fg or Kit.BLACK
    local cx, cy = u(50), u(50, true)
    local r = u(40, nil, true)
    for k = 0, 7 do                                         -- eight dashes, each a short arc
        local prev
        for deg = k * 45 + 11, k * 45 + 34, 3 do
            local a = math.rad(deg)
            local x, y = cx + r * math.cos(a), cy + r * math.sin(a)
            if prev then line(bb, prev[1], prev[2], x, y, math.max(3, w * 1.45), ink) end
            prev = { x, y }
        end
    end
    bb:paintCircle(math.floor(cx), math.floor(cy), math.floor(u(21, nil, true)), ink)
end

PICTURES.check = function(d)       -- a tick in a circle (connection test)
    local bb, u, w, bg = d.bb, d.u, d.w, d.bg
    ring(bb, u(50), u(50, true), u(42, nil, true), w, Kit.BLACK, bg)
    line(bb, u(28), u(52, true), u(44), u(68, true), w + 2, Kit.BLACK)
    line(bb, u(44), u(68, true), u(74), u(33, true), w + 2, Kit.BLACK)
end

PICTURES.pencil = function(d)      -- the SGF editor
    local bb, u, w, bg = d.bb, d.u, d.w, d.bg
    line(bb, u(26), u(74, true), u(74), u(26, true), w * 2, Kit.BLACK)
    line(bb, u(14), u(88, true), u(24), u(76, true), w, Kit.BLACK)
    bb:paintCircle(math.floor(u(80)), math.floor(u(20, true)), math.floor(u(9, nil, true)), Kit.BLACK)
    bb:paintRect(math.floor(u(10)), math.floor(u(90, true)), math.floor(u(40, nil, true)), math.max(2, math.floor(w / 2)), Kit.BLACK)
end

PICTURES.bowl = function(d)        -- a bowl of Go stones (Go Notes): a heap of stones over the rim of a round bowl on a low foot
    local bb, u, w = d.bb, d.u, d.w
    local function stone(cx, cy, r)
        bb:paintCircle(math.floor(u(cx)), math.floor(u(cy, true)), math.floor(u(r + 2.5, nil, true)), Kit.WHITE)
        bb:paintCircle(math.floor(u(cx)), math.floor(u(cy, true)), math.floor(u(r, nil, true)), Kit.BLACK)
    end
    for _, s in ipairs({ { 50, 24, 13 }, { 27, 34, 13 }, { 73, 34, 13 }, { 38, 44, 13 }, { 62, 44, 13 } }) do stone(s[1], s[2], s[3]) end
    local top, bottom = u(50, true), u(86, true)
    local cx, half_h = u(50), bottom - top
    local wide, narrow = u(42, nil, true), u(23, nil, true)
    local function half(py, inset)                         -- the half width of the bowl at a row (a round belly narrowing to the foot)
        local t = math.min(1, (py - top) / half_h)
        return narrow + (wide - narrow) * math.sqrt(math.max(0, 1 - t * t)) - inset
    end
    for py = math.floor(top), math.floor(bottom) do        -- black silhouette, then the white inside it
        local h = half(py, 0)
        bb:paintRect(math.floor(cx - h), py, math.max(1, math.ceil(2 * h)), 1, Kit.BLACK)
    end
    for py = math.floor(top + w), math.floor(bottom - w) do
        local h = half(py, w)
        if h > 0 then bb:paintRect(math.floor(cx - h), py, math.max(1, math.ceil(2 * h)), 1, Kit.WHITE) end
    end
    bb:paintRect(math.floor(u(32)), math.floor(bottom), math.ceil(u(36, nil, true)), math.max(2, math.floor(w * 1.4)), Kit.BLACK)   -- the foot
end

PICTURES.players = function(d)     -- two people: a black and a white stone facing each other
    local bb, u, w = d.bb, d.u, d.w
    bb:paintCircle(math.floor(u(27)), math.floor(u(50, true)), math.floor(u(22, nil, true)), Kit.BLACK)
    ring(bb, u(73), u(50, true), u(22, nil, true), w, Kit.BLACK, Kit.WHITE)
    bb:paintRect(math.floor(u(44)), math.floor(u(48, true)), math.floor(u(12, nil, true)), math.max(2, w), Kit.BLACK)
end

PICTURES.computer = function(d)
    local bb, u, w = d.bb, d.u, d.w
    Kit.border(bb, u(10), u(14, true), u(80, nil, true), u(54, nil, true), w, Kit.BLACK)
    bb:paintCircle(math.floor(u(50)), math.floor(u(41, true)), math.floor(u(13, nil, true)), Kit.BLACK)
    bb:paintRect(math.floor(u(42)), math.floor(u(68, true)), math.floor(u(16, nil, true)), math.floor(u(10, nil, true)), Kit.BLACK)
    bb:paintRect(math.floor(u(28)), math.floor(u(78, true)), math.floor(u(44, nil, true)), math.max(3, math.floor(w)), Kit.BLACK)
end

PICTURES.eye = function(d)         -- watching
    local bb, u, w, bg = d.bb, d.u, d.w, d.bg
    ring(bb, u(50), u(50, true), u(38, nil, true), w, Kit.BLACK, bg)
    bb:paintCircle(math.floor(u(50)), math.floor(u(50, true)), math.floor(u(17, nil, true)), Kit.BLACK)
    bb:paintCircle(math.floor(u(56)), math.floor(u(44, true)), math.floor(u(5, nil, true)), bg)
end

PICTURES.chat = function(d)
    local bb, u, w = d.bb, d.u, d.w
    Kit.border(bb, u(8), u(14, true), u(84, nil, true), u(52, nil, true), w, Kit.BLACK)
    line(bb, u(26), u(66, true), u(22), u(86, true), w, Kit.BLACK)
    line(bb, u(22), u(86, true), u(46), u(66, true), w, Kit.BLACK)
    for _, x in ipairs({ 30, 50, 70 }) do bb:paintCircle(math.floor(u(x)), math.floor(u(40, true)), math.floor(u(6, nil, true)), Kit.BLACK) end
end

PICTURES.refresh = function(d)     -- a circular arrow (screen refresh)
    local bb, u, w = d.bb, d.u, d.w
    local cx, cy, r = u(50), u(50, true), u(34, nil, true)
    local prev
    for deg = -60, 230, 6 do
        local a = math.rad(deg)
        local x, y = cx + r * math.cos(a), cy + r * math.sin(a)
        if prev then line(bb, prev[1], prev[2], x, y, w + 2, Kit.BLACK) end
        prev = { x, y }
    end
    -- the arrow head at the open end
    local a = math.rad(-60)
    local hx, hy = cx + r * math.cos(a), cy + r * math.sin(a)
    line(bb, hx, hy, hx + u(22, nil, true), hy - u(2, nil, true), w + 2, Kit.BLACK)
    line(bb, hx, hy, hx + u(2, nil, true), hy + u(22, nil, true), w + 2, Kit.BLACK)
end

PICTURES.pause = function(d)       -- the button pause: two bars in a circle
    local bb, u, w, bg = d.bb, d.u, d.w, d.bg
    ring(bb, u(50), u(50, true), u(42, nil, true), w, Kit.BLACK, bg)
    bb:paintRect(math.floor(u(35)), math.floor(u(30, true)), math.floor(u(11, nil, true)), math.floor(u(40, nil, true)), Kit.BLACK)
    bb:paintRect(math.floor(u(54)), math.floor(u(30, true)), math.floor(u(11, nil, true)), math.floor(u(40, nil, true)), Kit.BLACK)
end

PICTURES.sun = function(d)         -- keep awake: a sun
    local bb, u, w = d.bb, d.u, d.w
    bb:paintCircle(math.floor(u(50)), math.floor(u(50, true)), math.floor(u(20, nil, true)), Kit.BLACK)
    local rays = { { 0, -1 }, { 0.7, -0.7 }, { 1, 0 }, { 0.7, 0.7 }, { 0, 1 }, { -0.7, 0.7 }, { -1, 0 }, { -0.7, -0.7 } }
    for _, r in ipairs(rays) do
        line(bb, u(50) + r[1] * u(32, nil, true), u(50, true) + r[2] * u(32, nil, true),
                 u(50) + r[1] * u(45, nil, true), u(50, true) + r[2] * u(45, nil, true), w, Kit.BLACK)
    end
end

PICTURES.switch = function(d)      -- an on/off switch (optional features)
    local bb, u, w, bg = d.bb, d.u, d.w, d.bg
    Kit.border(bb, u(8), u(30, true), u(84, nil, true), u(40, nil, true), w, Kit.BLACK)
    bb:paintCircle(math.floor(u(70)), math.floor(u(50, true)), math.floor(u(15, nil, true)), Kit.BLACK)
    ring(bb, u(30), u(50, true), u(15, nil, true), math.max(2, math.floor(w * 0.8)), Kit.BLACK, bg)
end

PICTURES.coordinates = function(d)  -- a board corner with its letters and numbers
    local bb, u, w = d.bb, d.u, d.w
    for _, v in ipairs({ 36, 62, 88 }) do
        bb:paintRect(math.floor(u(v)), math.floor(u(30, true)), math.max(2, math.floor(w / 2)), math.floor(u(62, nil, true)), Kit.BLACK)
        bb:paintRect(math.floor(u(30)), math.floor(u(v, true)), math.floor(u(62, nil, true)), math.max(2, math.floor(w / 2)), Kit.BLACK)
    end
    for i, t in ipairs({ "A", "B", "C" }) do Kit.text_centered(bb, u(10 + i * 26), u(16, true), t, math.floor(u(20, nil, true)), Kit.BLACK, true) end
    for i, t in ipairs({ "1", "2", "3" }) do Kit.text_centered(bb, u(14), u(10 + i * 26, true), t, math.floor(u(20, nil, true)), Kit.BLACK, true) end
end

PICTURES.lock = function(d)         -- a padlock (saved sign-ins)
    local bb, u, w, bg = d.bb, d.u, d.w, d.bg
    ring(bb, u(50), u(40, true), u(24, nil, true), math.max(4, w + 1), Kit.BLACK, bg)
    bb:paintRect(math.floor(u(16)), math.floor(u(48, true)), math.floor(u(68, nil, true)), math.floor(u(44, nil, true)), Kit.BLACK)
    bb:paintCircle(math.floor(u(50)), math.floor(u(66, true)), math.floor(u(7, nil, true)), bg)
    bb:paintRect(math.floor(u(47)), math.floor(u(66, true)), math.max(3, math.floor(u(6, nil, true))), math.floor(u(14, nil, true)), bg)
end

-- A light bulb full of cog wheels, in grey on a white edge: the mark of a game an engine has analysed.
-- Not a tile picture, so it is not among NAMES.
function Icons.gear_bulb(bb, x, y, size)
    local grey = Kit.GRAY
    local function p(v) return math.floor(v * size / 100 + 0.5) end
    local function disc(cx, cy, r, c) bb:paintCircle(x + p(cx), y + p(cy), math.max(1, p(r)), c) end
    local function bar(cx, cy, half, h, c)
        bb:paintRect(x + p(cx - half), y + p(cy - h / 2), p(2 * half), math.max(1, p(h)), c)
        disc(cx - half, cy, h / 2, c); disc(cx + half, cy, h / 2, c)
    end
    -- the glass, then its neck narrowing to the cap; `grow` draws the white edge first
    local function bulb(grow, c)
        disc(50, 37, 34 + grow, c)
        for row = 56, 73 do
            local half = 27 - (row - 56) * 0.55 + grow
            bb:paintRect(x + p(50 - half), y + p(row), p(2 * half), p(2), c)
        end
        bar(50, 80, 15 + grow, 6 + grow, c); bar(50, 89, 12 + grow, 6 + grow, c); bar(50, 97, 7 + grow, 5 + grow, c)
    end
    bulb(4, Kit.WHITE)
    bulb(0, grey)
    for _, gear in ipairs({ { 38, 30, 13 }, { 66, 36, 10 }, { 49, 56, 12 } }) do
        local cx, cy, r = gear[1], gear[2], gear[3]
        for k = 0, 7 do
            local a = k * math.pi / 4
            disc(cx + r * math.cos(a), cy + r * math.sin(a), r * 0.24, Kit.WHITE)
        end
        disc(cx, cy, r * 0.92, Kit.WHITE)
        disc(cx, cy, r * 0.45, grey)
    end
end

-- The marks of a saved game (Elipsa): one small picture for each kind, drawn on a white edge so they read over a board. Like the
-- bulb, they are not tile pictures, so they are not among NAMES.
--   "ai-review"  the light bulb full of cog wheels        "played"     a thought bubble (lines played out in the game)
--   "commented"  two speech bubbles                        "pro"        a master sitting behind his board
--   anything else (a tag of the reader's own)              a label with a hole for a string
local function mark_tools(bb, x, y, size)
    local function p(v) return math.floor(v * size / 100 + 0.5) end
    local t = {}
    function t.disc(cx, cy, r, c) bb:paintCircle(x + p(cx), y + p(cy), math.max(1, p(r)), c) end
    function t.rect(x1, y1, x2, y2, c) bb:paintRect(x + p(x1), y + p(y1), math.max(1, p(x2) - p(x1)), math.max(1, p(y2) - p(y1)), c) end
    function t.rrect(x1, y1, x2, y2, r, c)                           -- a rectangle with round corners
        t.rect(x1 + r, y1, x2 - r, y2, c); t.rect(x1, y1 + r, x2, y2 - r, c)
        t.disc(x1 + r, y1 + r, r, c); t.disc(x2 - r, y1 + r, r, c); t.disc(x1 + r, y2 - r, r, c); t.disc(x2 - r, y2 - r, r, c)
    end
    function t.tri(ax, ay, bx, by, cx, cy, c)                         -- a small filled triangle, row by row
        local top, bottom = math.min(ay, by, cy), math.max(ay, by, cy)
        for row = top, bottom, 1 do
            local xs = {}
            for _, e in ipairs({ { ax, ay, bx, by }, { bx, by, cx, cy }, { cx, cy, ax, ay } }) do
                local y1, y2 = e[2], e[4]
                if (row >= math.min(y1, y2)) and (row <= math.max(y1, y2)) and y1 ~= y2 then
                    xs[#xs + 1] = e[1] + (row - y1) * (e[3] - e[1]) / (y2 - y1)
                end
            end
            if #xs >= 2 then t.rect(math.min(xs[1], xs[2]), row, math.max(xs[1], xs[2]) + 0.5, row + 1.2, c) end
        end
    end
    return t
end

function Icons.thought_bubble(bb, x, y, size)
    local t = mark_tools(bb, x, y, size)
    local puffs = { { 26, 52, 17 }, { 44, 36, 20 }, { 68, 38, 19 }, { 80, 56, 15 }, { 56, 62, 19 }, { 34, 66, 14 } }
    for _, c in ipairs(puffs) do t.disc(c[1], c[2], c[3] + 4, Kit.WHITE) end                 -- the white edge
    t.disc(18, 86, 9, Kit.WHITE); t.disc(8, 95, 6, Kit.WHITE)
    for _, c in ipairs(puffs) do t.disc(c[1], c[2], c[3], Kit.BLACK) end
    t.disc(18, 86, 6, Kit.BLACK); t.disc(8, 95, 3.5, Kit.BLACK)                              -- the trail of small bubbles
    for _, c in ipairs(puffs) do t.disc(c[1], c[2], c[3] - 5, Kit.WHITE) end
    for _, c in ipairs({ { 48, 50, 21 }, { 62, 52, 17 }, { 38, 56, 15 }, { 56, 42, 14 } }) do t.disc(c[1], c[2], c[3], Kit.WHITE) end   -- fills the joins
    t.disc(18, 86, 3.2, Kit.WHITE); t.disc(8, 95, 1.6, Kit.WHITE)
end

function Icons.speech_bubbles(bb, x, y, size)
    local t = mark_tools(bb, x, y, size)
    -- the back bubble (upper left, outlined, three dots), then the front one (lower right, filled, two lines)
    t.rrect(2, 6, 64, 54, 14, Kit.WHITE); t.tri(10, 50, 8, 74, 32, 52, Kit.WHITE)
    t.rrect(34, 36, 98, 84, 14, Kit.WHITE); t.tri(84, 80, 92, 100, 66, 82, Kit.WHITE)
    t.rrect(6, 10, 60, 50, 11, Kit.BLACK); t.tri(13, 46, 12, 68, 30, 48, Kit.BLACK)
    t.rrect(11, 15, 55, 45, 7, Kit.WHITE); t.tri(17, 45, 16, 60, 27, 46, Kit.WHITE)
    for _, cx in ipairs({ 22, 33, 44 }) do t.disc(cx, 30, 3.6, Kit.BLACK) end
    t.rrect(38, 40, 94, 80, 11, Kit.BLACK); t.tri(80, 76, 88, 94, 66, 78, Kit.BLACK)
    t.rect(48, 53, 84, 58, Kit.WHITE); t.rect(48, 64, 74, 69, Kit.WHITE)
end

function Icons.pro_player(bb, x, y, size)
    local t = mark_tools(bb, x, y, size)
    local function figure(grow, ink)
        t.disc(50, 24, 16 + grow, ink)                                                        -- the head
        t.rrect(16 - grow, 42 - grow, 84 + grow, 72 + grow, 12, ink)                          -- the shoulders in a wide robe
        t.rect(44 - grow, 36 - grow, 56 + grow, 48, ink)                                      -- the neck
    end
    -- the board's top, a trapezoid seen from the front: narrower at the back
    local function top(grow, c)
        for row = 56 - grow, 80 + grow, 0.8 do
            local f = (row - 56) / 24
            t.rect(21 - 13 * f - grow, row, 79 + 13 * f + grow, row + 1.4, c)
        end
    end
    figure(4, Kit.WHITE); top(4, Kit.WHITE); t.rect(6, 78, 94, 95, Kit.WHITE)
    figure(0, Kit.BLACK)
    t.disc(50, 24, 12, Kit.WHITE)                                                             -- a bare head
    t.disc(45, 23, 1.6, Kit.BLACK); t.disc(55, 23, 1.6, Kit.BLACK); t.rect(46, 30, 54, 31.6, Kit.BLACK)
    t.rrect(19, 45, 81, 69, 9, Kit.GRAY)                                                      -- the robe
    top(0, Kit.BLACK); top(-3, Kit.WHITE)
    for k = 1, 5 do                                                                           -- the lines run to the viewer
        for row = 59, 77, 1 do
            local f = (row - 56) / 24
            local left, right = 21 - 13 * f, 79 + 13 * f
            t.rect(left + (right - left) * k / 6 - 0.9, row, left + (right - left) * k / 6 + 0.9, row + 1.4, Kit.BLACK)
        end
    end
    for _, gy in ipairs({ 63, 69, 75 }) do t.rect(14, gy, 86, gy + 1.5, Kit.BLACK) end
    t.rect(8, 80, 92, 88, Kit.BLACK)                                                          -- the thick edge of the board
    t.rect(16, 88, 26, 95, Kit.BLACK); t.rect(74, 88, 84, 95, Kit.BLACK)                     -- its legs
end

function Icons.copies(bb, x, y, size)                  -- two sheets one behind the other, each with lines: the same game saved twice
    local t = mark_tools(bb, x, y, size)
    t.rect(2, 2, 66, 70, Kit.WHITE); t.rect(30, 30, 98, 98, Kit.WHITE)                     -- the white edge
    t.rect(6, 6, 62, 66, Kit.BLACK); t.rect(9, 9, 59, 63, Kit.WHITE)                       -- the sheet behind (outlined)
    t.rect(34, 34, 94, 94, Kit.BLACK); t.rect(37, 37, 91, 91, Kit.GRAY)                    -- the sheet in front (grey)
    for _, ly in ipairs({ 48, 60, 72 }) do t.rect(44, ly, 84, ly + 5, Kit.WHITE) end
    t.disc(22, 24, 6, Kit.BLACK); t.disc(40, 24, 6, Kit.WHITE); t.rect(16, 42, 52, 46, Kit.BLACK)
end

-- A five-pointed star (a favourite book), a ribbon (to read), an open book (a reference book)
function Icons.star(bb, x, y, size)
    local t = mark_tools(bb, x, y, size)
    local function star(R, r, c)
        local pts = {}
        for k = 0, 9 do
            local rad = (k % 2 == 0) and R or r
            local a = -math.pi / 2 + k * math.pi / 5
            pts[#pts + 1] = { 50 + rad * math.cos(a), 54 + rad * math.sin(a) }
        end
        for k = 1, 10 do
            local a, b = pts[k], pts[k % 10 + 1]
            t.tri(50, 54, a[1], a[2], b[1], b[2], c)
        end
    end
    star(50, 24, Kit.WHITE); star(45, 19, Kit.BLACK)
end

function Icons.ribbon(bb, x, y, size)
    local t = mark_tools(bb, x, y, size)
    t.rect(22, 2, 78, 98, Kit.WHITE); t.tri(22, 98, 50, 72, 78, 98, Kit.WHITE)
    t.rect(28, 6, 72, 94, Kit.BLACK); t.tri(28, 95, 50, 70, 72, 95, Kit.WHITE)
    t.rect(38, 16, 62, 21, Kit.WHITE); t.rect(38, 28, 62, 33, Kit.WHITE)
end

function Icons.open_book(bb, x, y, size)
    local t = mark_tools(bb, x, y, size)
    t.rect(2, 18, 98, 88, Kit.WHITE)
    t.rect(6, 22, 94, 84, Kit.BLACK)
    t.rect(10, 26, 48, 80, Kit.WHITE); t.rect(52, 26, 90, 80, Kit.WHITE)
    for _, ly in ipairs({ 36, 46, 56, 66 }) do t.rect(15, ly, 43, ly + 3, Kit.BLACK); t.rect(57, ly, 85, ly + 3, Kit.BLACK) end
end

function Icons.tag_label(bb, x, y, size)
    local t = mark_tools(bb, x, y, size)
    local function label(grow, c)
        t.rrect(30 - grow, 18 - grow, 94 + grow, 82 + grow, 8, c)
        t.tri(4 - grow, 50, 34 + grow, 12 - grow, 34 + grow, 88 + grow, c)
    end
    label(4, Kit.WHITE); label(0, Kit.BLACK)
    t.disc(26, 50, 6.5, Kit.WHITE)                                                            -- the hole for the string
    t.rect(46, 38, 82, 43, Kit.WHITE); t.rect(46, 54, 72, 59, Kit.WHITE)
end

-- The mark for a tag id (ids: "ai-review", "played", "commented", "pro", or a name the reader gave), size x size at (x, y)
function Icons.tag(bb, id, x, y, size)
    if id == "ai-review" then return Icons.gear_bulb(bb, x, y, size)
    elseif id == "played" then return Icons.thought_bubble(bb, x, y, size)
    elseif id == "commented" then return Icons.speech_bubbles(bb, x, y, size)
    elseif id == "pro" then return Icons.pro_player(bb, x, y, size)
    elseif id == "copies" then return Icons.copies(bb, x, y, size)
    elseif id == "favourite" then return Icons.star(bb, x, y, size)
    elseif id == "to-read" then return Icons.ribbon(bb, x, y, size)
    elseif id == "reference" then return Icons.open_book(bb, x, y, size)
    elseif id == "dgs" then return Icons.draw(bb, "dragon", x, y, size, Kit.WHITE) end
    return Icons.tag_label(bb, x, y, size)
end

-- Dragon Go Server: two dragons in a yin-yang, from a bitmap (ui/dragon_icon.lua, made by tools/make_dragon_icon.py)
local DRAGON_GREYS = { ["0"] = Kit.BLACK, ["1"] = Kit.DARK, ["2"] = Kit.MID, ["3"] = Kit.WHITE }
PICTURES.dragon = function(d)
    local bb, x0, y0, size = d.bb, d.u(0), d.u(0, true), d.u(100, nil, true)
    local ok, bitmap = pcall(require, "goreader.ui.dragon_icon")
    if not ok then return PICTURES.mail(d) end
    local scale = size / bitmap.size
    for row, runs in ipairs(bitmap.rows) do
        local x = 0
        for value, length in runs:gmatch("(.)(%x%x)") do
            length = tonumber(length, 16)
            local grey = DRAGON_GREYS[value]
            if grey then
                bb:paintRect(math.floor(x0 + x * scale), math.floor(y0 + (row - 1) * scale),
                    math.ceil(length * scale), math.ceil(scale), grey)
            end
            x = x + length
        end
    end
end

-- Dragon Go Server on the Elipsa: a Go board seen from an angle, a thick slab with a grid and a few stones
local function fill_poly(bb, pts, c)                    -- a filled convex polygon, row by row
    local top, bot = math.huge, -math.huge
    for _, p in ipairs(pts) do top = math.min(top, p[2]); bot = math.max(bot, p[2]) end
    for yy = math.floor(top), math.ceil(bot) do
        local lo, hi
        for i = 1, #pts do
            local a, b = pts[i], pts[i % #pts + 1]
            if a[2] ~= b[2] and yy >= math.min(a[2], b[2]) and yy <= math.max(a[2], b[2]) then
                local x = a[1] + (b[1] - a[1]) * (yy - a[2]) / (b[2] - a[2])
                lo = lo and math.min(lo, x) or x; hi = hi and math.max(hi, x) or x
            end
        end
        if lo then bb:paintRect(math.floor(lo), yy, math.max(1, math.ceil(hi - lo)), 1, c) end
    end
end

local function fill_ellipse(bb, cx, cy, rx, ry, c)
    for yy = -math.floor(ry), math.floor(ry) do
        local half = rx * math.sqrt(math.max(0, 1 - (yy / ry) ^ 2))
        bb:paintRect(math.floor(cx - half), math.floor(cy) + yy, math.max(1, math.ceil(2 * half)), 1, c)
    end
end

PICTURES.goboard = function(d)
    local bb = d.bb
    local x0, y0, size = d.u(0), d.u(0, true), d.u(100, nil, true)
    local function pt(u, v)                              -- a point on the board's top (0..1 each way) -> pixels
        return { x0 + size * (0.5 + (u - v) * 0.47), y0 + size * (0.1 + (u + v) * 0.31) }
    end
    local thick = size * 0.19
    local stroke = math.max(3, math.floor(size * 0.03))
    local function stroke_line(p, q, w)
        local steps = math.max(math.abs(q[1] - p[1]), math.abs(q[2] - p[2]), 1)
        for k = 0, steps do
            bb:paintRect(math.floor(p[1] + (q[1] - p[1]) * k / steps - w / 2), math.floor(p[2] + (q[2] - p[2]) * k / steps - w / 2), w, w, Kit.BLACK)
        end
    end
    local function outlined(pts, fill)                   -- a white shape with a black outline
        fill_poly(bb, pts, fill or Kit.WHITE)
        for i = 1, #pts do stroke_line(pts[i], pts[i % #pts + 1], stroke) end
    end
    local function down(p, dy) return { p[1], p[2] + dy } end
    local W, S, E, N = pt(0, 1), pt(1, 1), pt(1, 0), pt(0, 0)
    -- the two sides of the slab, then the top
    outlined({ W, S, down(S, thick), down(W, thick) })
    outlined({ S, E, down(E, thick), down(S, thick) }, Kit.LIGHT)
    outlined({ N, E, S, W })
    -- the grid: three lines each way
    local g0, g1 = 0.2, 0.8
    local thin = math.max(2, math.floor(size * 0.016))
    for i = 0, 2 do
        local t = g0 + (g1 - g0) * i / 2
        stroke_line(pt(t, g0), pt(t, g1), thin); stroke_line(pt(g0, t), pt(g1, t), thin)
    end
    -- stones on the crossings, back to front: black ones solid, white ones outlined
    local stones = { { 1, 0, "B" }, { 2, 1, "B" }, { 1, 1, "W" }, { 0, 1, "W" } }
    table.sort(stones, function(a, b) return a[1] + a[2] < b[1] + b[2] end)
    local rx, ry = size * 0.1, size * 0.062
    for _, st in ipairs(stones) do
        local c = pt(g0 + (g1 - g0) * st[1] / 2, g0 + (g1 - g0) * st[2] / 2)
        local cx, cy = c[1], c[2]
        fill_ellipse(bb, cx, cy + ry * 0.55, rx, ry, Kit.BLACK)                  -- the stone's thickness
        fill_ellipse(bb, cx, cy, rx, ry, Kit.BLACK)
        if st[3] == "W" then fill_ellipse(bb, cx, cy, rx - stroke, ry - stroke * 0.7, Kit.WHITE) end
    end
end

-- Dragon Go Server on the Elipsa: the board seen from above, grey squares, lines through the middle of each, a few stones
PICTURES.board2d = function(d)
    local bb = d.bb
    local x0, y0, size = math.floor(d.u(0)), math.floor(d.u(0, true)), math.floor(d.u(100, nil, true))
    local cell = math.floor(size / 5)
    local side = cell * 5
    bb:paintRect(x0, y0, side, side, Kit.LIGHT)
    local lw = math.max(3, math.floor(size * 0.03))
    for i = 0, 4 do
        local c = math.floor((i + 0.5) * cell)
        bb:paintRect(x0 + c - math.floor(lw / 2), y0 + math.floor(cell * 0.5), lw, cell * 4, Kit.BLACK)
        bb:paintRect(x0 + math.floor(cell * 0.5), y0 + c - math.floor(lw / 2), cell * 4, lw, Kit.BLACK)
    end
    local stones = { { 2, 0, "B" }, { 1, 1, "B" }, { 1, 2, "B" }, { 4, 2, "B" }, { 0, 2, "W" }, { 2, 2, "W" }, { 1, 3, "W" }, { 2, 4, "W" } }
    local r = math.floor(cell * 0.47)
    for _, st in ipairs(stones) do
        local cx, cy = x0 + math.floor((st[1] + 0.5) * cell), y0 + math.floor((st[2] + 0.5) * cell)
        bb:paintCircle(cx, cy, r, Kit.BLACK)
        if st[3] == "W" then bb:paintCircle(cx, cy, r - math.max(3, math.floor(size * 0.025)), Kit.WHITE) end
    end
end

Icons.NAMES = {}
for name in pairs(PICTURES) do if name ~= "goboard" and name ~= "board2d" and name ~= "localsend" and name ~= "bowl" and name ~= "kifu" and name ~= "more" and name ~= "gobook" and name ~= "exit" and name ~= "gobooks" and not name:find("^gobook_") then Icons.NAMES[#Icons.NAMES + 1] = name end end        -- the Elipsa's own: not in the Forma's set
table.sort(Icons.NAMES)

function Icons.draw(bb, name, x, y, size, bg, fg)
    local picture = PICTURES[name]
    bg = bg or Kit.WHITE
    local d = {
        bb = bb, bg = bg, fg = fg, w = math.max(2, math.floor(size * 0.055)),
        -- unit 0..100 -> pixels; `vertical` shifts to the box's top, `length` is a size, not a position
        u = function(v, vertical, length)
            if length then return v * size / 100 end
            return (vertical and y or x) + v * size / 100
        end,
    }
    if not picture then
        bb:paintCircle(math.floor(x + size / 2), math.floor(y + size / 2), math.floor(size * 0.4), Kit.BLACK)
        return
    end
    picture(d)
end

return Icons

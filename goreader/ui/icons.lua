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
    elseif id == "reference" then return Icons.open_book(bb, x, y, size) end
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
for name in pairs(PICTURES) do if name ~= "goboard" and name ~= "board2d" and name ~= "localsend" then Icons.NAMES[#Icons.NAMES + 1] = name end end        -- the Elipsa's own: not in the Forma's set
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

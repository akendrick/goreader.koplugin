--[[
    goreader/ui/topbar.lua - the strip of icons along the top of a page (the Elipsa's "large" layout).

        [back] [home]   title         [this page's icons]   [go to]

    Back and Home are always at the left and the Go-to menu always at the right; only the icons in the middle change
    from page to page. This replaces the row of text buttons that used to run along the bottom.

        Topbar.height()                                   -- pixels (one row)
        Topbar.paint_bottom(bb, x, y, w, spec)            -- the page's own icons in a row along the bottom
        Topbar.icon(bb, glyph, x, y, w, h, enabled, badge) -- one bare icon centred in a box
        Topbar.paint(bb, x, y, w, spec) -> rects          -- draws it; rects = { {id, x, y, w, h, enabled}, ... }
        Topbar.glyph(bb, name, x, y, size, ink)           -- one icon, drawn from lines and discs

    spec = {
        title = "Dragon Go",
        back = true,                                      -- the Back arrow at the left (a top-level page has none)
        home = true, goto_menu = true,                    -- shown only if the plugin has set Topbar.hooks for them
        close = false,                                    -- a cross at the far right instead of Go-to (the home screen)
        icons = { { id = "prev", glyph = "chevron_left", enabled = true },
                  { id = "page", label = "1/3" },         -- text, not a button
                  { sep = true },
                  { id = "list", glyph = "list" } },
    }

    Topbar.hooks = { home = fn(), destinations = fn() -> { {label, run} ... }, menu = fn() -> tiles } are set by main.lua.
    Topbar.goto_menu(leave) opens the menu (the home screen's tiles, small; a list of places without hooks.menu);
    `leave(fn)` closes the page that is showing, then runs fn.
--]]

local Kit = require("goreader.ui.kit")

local Topbar = { hooks = {} }

-- ---------------------------------------------------------------------------
-- Icons
-- ---------------------------------------------------------------------------

local function line(bb, x1, y1, x2, y2, w, c)
    local dx, dy = x2 - x1, y2 - y1
    local steps = math.max(math.abs(dx), math.abs(dy), 1)
    local half = w / 2
    for i = 0, steps do
        bb:paintRect(math.floor(x1 + dx * i / steps - half), math.floor(y1 + dy * i / steps - half), math.ceil(w), math.ceil(w), c)
    end
end

local function frame(bb, x, y, w, h, t, c)
    bb:paintRect(math.floor(x), math.floor(y), math.ceil(w), math.ceil(t), c)
    bb:paintRect(math.floor(x), math.floor(y + h - t), math.ceil(w), math.ceil(t), c)
    bb:paintRect(math.floor(x), math.floor(y), math.ceil(t), math.ceil(h), c)
    bb:paintRect(math.floor(x + w - t), math.floor(y), math.ceil(t), math.ceil(h), c)
end

-- Each glyph draws in a 0..100 box through p(x, y) and sizes through s(n); `w` is the stroke, `c` the ink
local GLYPHS = {}

GLYPHS.back = function(g)
    g.line(72, 50, 26, 50); g.line(26, 50, 50, 26); g.line(26, 50, 50, 74)
end
GLYPHS.first = function(g) g.rect(18, 22, 9, 56); g.line(72, 22, 40, 50); g.line(40, 50, 72, 78) end
GLYPHS.last = function(g) g.rect(73, 22, 9, 56); g.line(28, 22, 60, 50); g.line(60, 50, 28, 78) end
GLYPHS.chat = function(g)                          -- two speech bubbles, each with three dots
    g.rrect(4, 8, 58, 44, 10); g.tri(14, 48, 14, 70, 32, 50)
    g.rrect(32, 32, 64, 48, 10, Kit.WHITE)         -- a white edge round the front bubble
    g.rrect(36, 36, 56, 40, 9); g.tri(76, 72, 82, 92, 62, 74)
    for _, cx in ipairs({ 18, 30, 42 }) do g.disc(cx, 30, 4.2, Kit.WHITE) end
    for _, cx in ipairs({ 52, 64, 76 }) do g.disc(cx, 56, 4.2, Kit.WHITE) end
end
GLYPHS.back10 = function(g) g.line(32, 26, 10, 50); g.line(10, 50, 32, 74); g.text(66, 51, "10", 40) end
GLYPHS.ahead10 = function(g) g.text(34, 51, "10", 40); g.line(68, 26, 90, 50); g.line(90, 50, 68, 74) end
GLYPHS.replay5 = function(g)                       -- a circular arrow turning back, with a 5 in it: replay the last 5 moves
    local cx, cy, r = 50, 54, 38
    local function at(deg) local a = math.rad(deg); return cx + r * math.sin(a), cy - r * math.cos(a) end
    local px, py
    for deg = 300, 36, -8 do                       -- from the upper left, round the bottom, up to the upper right
        local x, y = at(deg)
        if px then g.line(px, py, x, y) end
        px, py = x, y
    end
    local ex, ey = at(30)                          -- the head, where the arc ends, pointing on (back) towards the upper left
    local dx, dy = -math.cos(math.rad(30)), -math.sin(math.rad(30))
    local nx, ny = -dy, dx
    g.tri(ex + dx * 19, ey + dy * 19, ex + nx * 16, ey + ny * 16, ex - nx * 16, ey - ny * 16)
    g.text(50, 56, "5", 54)
end
GLYPHS.thought = function(g)                       -- a thought bubble: Play it out
    local puffs = { { 26, 46, 19 }, { 44, 30, 22 }, { 69, 32, 21 }, { 81, 50, 17 }, { 57, 56, 21 }, { 34, 60, 16 } }
    for _, p in ipairs(puffs) do g.disc(p[1], p[2], p[3]) end
    for _, p in ipairs(puffs) do g.disc(p[1], p[2], p[3] - 7, Kit.WHITE) end
    g.disc(50, 44, 22, Kit.WHITE)
    g.disc(20, 83, 10); g.disc(20, 83, 4, Kit.WHITE); g.disc(6, 95, 6)
end
GLYPHS.more = function(g) for _, cx in ipairs({ 20, 50, 80 }) do g.disc(cx, 50, 8) end end
GLYPHS.numbers = function(g)                       -- stones numbered 1 and 2 on the lines of a board
    g.line(6, 32, 94, 32, 4); g.line(6, 68, 94, 68, 4); g.line(32, 6, 32, 94, 4); g.line(68, 6, 68, 94, 4)
    g.disc(32, 32, 26); g.text(32, 33, "1", 38, Kit.WHITE)
    g.disc(68, 68, 26); g.disc(68, 68, 21, Kit.WHITE); g.text(68, 69, "2", 38)
end
GLYPHS.err_prev = function(g) g.line(32, 26, 10, 50); g.line(10, 50, 32, 74); g.rect(62, 18, 11, 40); g.disc(67.5, 74, 7) end
GLYPHS.err_next = function(g) g.rect(27, 18, 11, 40); g.disc(32.5, 74, 7); g.line(68, 26, 90, 50); g.line(90, 50, 68, 74) end
GLYPHS.play = function(g) g.tri(26, 12, 26, 88, 86, 50) end
GLYPHS.pause = function(g) g.rect(26, 16, 15, 68); g.rect(59, 16, 15, 68) end
GLYPHS.flag = function(g)                          -- a pennant on a pole
    g.rect(20, 10, 8, 82); g.tri(28, 14, 86, 34, 28, 54)
end
GLYPHS.chevron_left = function(g) g.line(64, 20, 34, 50); g.line(34, 50, 64, 80) end
GLYPHS.chevron_right = function(g) g.line(36, 20, 66, 50); g.line(66, 50, 36, 80) end
GLYPHS.home = function(g)
    g.line(10, 52, 50, 16); g.line(50, 16, 90, 52)
    g.line(24, 46, 24, 86); g.line(24, 86, 76, 86); g.line(76, 86, 76, 46)
    g.rect(43, 60, 14, 26)
end
GLYPHS.list = function(g)
    for _, y in ipairs({ 26, 50, 74 }) do g.disc(18, y, 6); g.rect(34, y - 3.5, 50, 7) end
end
GLYPHS.menu = function(g)
    for _, y in ipairs({ 26, 50, 74 }) do g.rect(16, y - 4, 68, 8) end
end
GLYPHS.boardmenu = function(g)                      -- the menu: a small Go board with a black and a white stone (the Go book corner's picture)
    g.frame(8, 8, 84, 84)
    g.rect(8, 36, 84, 4); g.rect(8, 64, 84, 4); g.rect(36, 8, 4, 84); g.rect(64, 8, 4, 84)
    g.disc(38, 38, 15)
    g.disc(66, 66, 15); g.disc(66, 66, 10, Kit.WHITE)
end
GLYPHS.openbook = function(g)                     -- an open book (Open book)
    g.frame(8, 22, 84, 58); g.rect(48, 22, 4, 58)
    g.rect(16, 38, 24, 4); g.rect(16, 54, 24, 4); g.rect(60, 38, 24, 4); g.rect(60, 54, 24, 4)
end
GLYPHS.notepad = function(g)                      -- a page with lines of writing (the note on this move)
    g.frame(18, 10, 64, 80)
    g.rect(30, 30, 40, 4); g.rect(30, 46, 40, 4); g.rect(30, 62, 26, 4)
end
GLYPHS.grid = function(g)
    for _, p in ipairs({ { 14, 14 }, { 54, 14 }, { 14, 54 }, { 54, 54 } }) do g.frame(p[1], p[2], 32, 32) end
end
GLYPHS.mail = function(g) g.frame(8, 24, 84, 56); g.line(10, 26, 50, 56); g.line(50, 56, 90, 26) end   -- an envelope: messages
GLYPHS.forward = function(g) g.line(28, 50, 74, 50); g.line(74, 50, 50, 26); g.line(74, 50, 50, 74) end   -- on to the main menu
GLYPHS.history = function(g)                       -- a clock face: past games
    g.disc(50, 50, 40); g.disc(50, 50, 31, Kit.WHITE)
    g.line(50, 50, 50, 26); g.line(50, 50, 68, 60)
end
GLYPHS.plus = function(g) g.rect(44, 14, 12, 72); g.rect(14, 44, 72, 12) end
GLYPHS.check = function(g) g.line(18, 54, 40, 76); g.line(40, 76, 84, 26) end
-- Submit and go on to the next game: a small check mark, then an arrow
GLYPHS.check_next = function(g)
    g.line(6, 54, 22, 70); g.line(22, 70, 50, 30)
    g.line(58, 50, 92, 50); g.line(74, 32, 92, 50); g.line(92, 50, 74, 68)
end
GLYPHS.close = function(g) g.line(22, 22, 78, 78); g.line(78, 22, 22, 78) end
GLYPHS.search = function(g)
    g.ring(42, 42, 26); g.line(62, 62, 86, 86)
end
GLYPHS.trash = function(g)
    g.line(14, 28, 86, 28); g.line(38, 28, 38, 16); g.line(38, 16, 62, 16); g.line(62, 16, 62, 28)
    g.line(24, 28, 30, 88); g.line(30, 88, 70, 88); g.line(70, 88, 76, 28)
    g.line(42, 40, 44, 76); g.line(58, 40, 56, 76)
end
GLYPHS.filter = function(g)                        -- a funnel
    g.tri(8, 16, 92, 16, 50, 62); g.rect(42, 44, 16, 44)
end
GLYPHS.scan = function(g)                          -- the four corners of a frame
    for _, c in ipairs({ { 14, 14, 1, 1 }, { 86, 14, -1, 1 }, { 14, 86, 1, -1 }, { 86, 86, -1, -1 } }) do
        g.line(c[1], c[2], c[1] + 24 * c[3], c[2]); g.line(c[1], c[2], c[1], c[2] + 24 * c[4])
    end
    g.disc(50, 50, 7)
end
GLYPHS.refresh = function(g)                       -- two thick arrows chasing each other round a circle
    local function half(turn)
        local from, to = 205 + turn, 320 + turn
        local prev
        for deg = from, to, 6 do
            local a = math.rad(deg)
            local x, y = 50 + 33 * math.cos(a), 50 + 33 * math.sin(a)
            if prev then g.line(prev[1], prev[2], x, y, 11) end
            prev = { x, y }
        end
        local a = math.rad(to)                       -- the head at the end, pointing the way the arrow runs
        local ex, ey = 50 + 33 * math.cos(a), 50 + 33 * math.sin(a)
        local dx, dy = -math.sin(a), math.cos(a)
        local nx, ny = math.cos(a), math.sin(a)
        g.tri(ex + dx * 20, ey + dy * 20, ex + nx * 19, ey + ny * 19, ex - nx * 19, ey - ny * 19)
    end
    half(0); half(180)
end

function Topbar.glyph(bb, name, x, y, size, ink)
    ink = ink or Kit.BLACK
    local stroke = math.max(2, math.floor(size * 0.085))
    local function px(v) return v * size / 100 end
    local g = {
        line = function(x1, y1, x2, y2, wide) line(bb, x + px(x1), y + px(y1), x + px(x2), y + px(y2), wide and math.max(2, px(wide)) or stroke, ink) end,
        rect = function(rx, ry, rw, rh, c) bb:paintRect(math.floor(x + px(rx)), math.floor(y + px(ry)), math.ceil(px(rw)), math.ceil(px(rh)), c or ink) end,
        rrect = function(rx, ry, rw, rh, r, c)               -- a rectangle with round corners
            c = c or ink
            local d = px(r)
            bb:paintRect(math.floor(x + px(rx) + d), math.floor(y + px(ry)), math.ceil(px(rw) - 2 * d), math.ceil(px(rh)), c)
            bb:paintRect(math.floor(x + px(rx)), math.floor(y + px(ry) + d), math.ceil(px(rw)), math.ceil(px(rh) - 2 * d), c)
            for _, cx in ipairs({ rx + r, rx + rw - r }) do
                for _, cy in ipairs({ ry + r, ry + rh - r }) do
                    bb:paintCircle(math.floor(x + px(cx)), math.floor(y + px(cy)), math.max(1, math.floor(d)), c)
                end
            end
        end,
        tri = function(x1, y1, x2, y2, x3, y3, c)            -- a filled triangle, row by row
            c = c or ink
            local top, bot = math.min(y1, y2, y3), math.max(y1, y2, y3)
            for yy = math.floor(px(top)), math.ceil(px(bot)) do
                local v = yy * 100 / size
                local lo, hi
                for _, e in ipairs({ { x1, y1, x2, y2 }, { x2, y2, x3, y3 }, { x3, y3, x1, y1 } }) do
                    local ay, by = e[2], e[4]
                    if (v >= math.min(ay, by)) and (v <= math.max(ay, by)) and ay ~= by then
                        local xv = e[1] + (e[3] - e[1]) * (v - ay) / (by - ay)
                        lo = lo and math.min(lo, xv) or xv; hi = hi and math.max(hi, xv) or xv
                    end
                end
                if lo then bb:paintRect(math.floor(x + px(lo)), math.floor(y) + yy, math.max(1, math.ceil(px(hi - lo))), 1, c) end
            end
        end,
        frame = function(rx, ry, rw, rh) frame(bb, x + px(rx), y + px(ry), px(rw), px(rh), stroke, ink) end,
        text = function(cx, cy, str, size, c)                -- bold text centred on (cx, cy)
            Kit.text_centered(bb, x + px(cx), y + px(cy), str, math.floor(px(size)), c or ink, true)
        end,
        disc = function(cx, cy, r, c) bb:paintCircle(math.floor(x + px(cx)), math.floor(y + px(cy)), math.max(1, math.floor(px(r))), c or ink) end,
        ring = function(cx, cy, r)
            bb:paintCircle(math.floor(x + px(cx)), math.floor(y + px(cy)), math.floor(px(r)), ink)
            bb:paintCircle(math.floor(x + px(cx)), math.floor(y + px(cy)), math.max(1, math.floor(px(r)) - stroke), Kit.WHITE)
        end,
    }
    local fn = GLYPHS[name]
    if fn then fn(g) else g.disc(50, 50, 30) end
end

Topbar.GLYPHS = {}
for name in pairs(GLYPHS) do Topbar.GLYPHS[#Topbar.GLYPHS + 1] = name end
table.sort(Topbar.GLYPHS)

-- ---------------------------------------------------------------------------
-- The strip
-- ---------------------------------------------------------------------------

-- One row of the strip is 14 mm tall: icons about 9 mm across with room round them, easy to hit with a thumb.
function Topbar.height(mm) return (mm or Kit.mm)(14) end

-- A bare icon (no box round it) centred in the box x, y, w, h; a greyed icon is a disabled one. A badge is a small
-- number at its top right corner (unread messages).
function Topbar.icon(bb, glyph, x, y, w, h, enabled, badge, on, caption)
    local ink = (enabled == false) and Kit.MID or Kit.BLACK
    if on then                                                       -- a switched-on toggle: a frame round it
        local fs = math.min(w, h) - 2 * Kit.mm(1)
        Kit.border(bb, x + math.floor((w - fs) / 2), y + math.floor((h - fs) / 2), fs, fs, 3, Kit.BLACK)
    end
    local g = math.floor(math.min(w, h) * 0.74)
    local gx, gy = x + math.floor((w - g) / 2), y + math.floor((h - g) / 2)
    if caption then                                                  -- a word under the picture: the picture is a little smaller, higher
        g = math.floor(math.min(w, h) * 0.64)
        gx, gy = x + math.floor((w - g) / 2), y + Kit.mm(0.8)
    end
    Topbar.glyph(bb, glyph, gx, gy, g, ink)
    if caption then Kit.text_centered(bb, x + w / 2, y + h - Kit.mm(2.4), caption, Kit.mm(3.4), ink, true) end
    if badge then
        local px = Kit.mm(3.6)
        local tw = Kit.text_width(bb, badge, px, true)
        Kit.fill(bb, gx + g - math.floor(tw / 2) - Kit.mm(0.4), gy - Kit.mm(0.6), tw + Kit.mm(1.6), px + Kit.mm(0.8), Kit.WHITE)
        Kit.text_left(bb, gx + g - math.floor(tw / 2) + Kit.mm(0.4), gy + Kit.mm(0.6) + px / 2 - Kit.mm(0.6), badge, px, Kit.BLACK, true)
    end
end

local function label_px() return Kit.mm(6) end
function Topbar.CHIP_PX() return Kit.mm(4.6) end        -- the name in a switched-on box

function Topbar.paint(bb, x, y, w, spec)
    local h = spec.height_mm and Kit.mm(spec.height_mm) or Topbar.height()      -- the home page's strip is taller
    local m, gap = Kit.mm(0.7), Kit.mm(1)
    local side = h - 2 * m
    local rects = {}
    Kit.fill(bb, x, y, w, h, Kit.WHITE)
    local items = spec.icons or {}
    local has_goto = spec.goto_menu and Topbar.hooks.destinations
    local has_home = spec.home and Topbar.hooks.home

    -- Everything shares the width: shrink the icons (never below 11 mm) if they would not fit
    local n, fixed = 0, 2 * m
    if spec.back then n = n + 1 end
    if has_home then n = n + 1 end
    if spec.close or has_goto then n = n + 1 end
    for _, it in ipairs(items) do
        if it.sep then fixed = fixed + Kit.mm(3)
        elseif it.label then fixed = fixed + Kit.text_width(bb, it.label, label_px(), true) + Kit.mm(8)
        else
            n = n + 1
            if it.chip and it.chip.active then fixed = fixed + Kit.text_width(bb, it.chip.text, Topbar.CHIP_PX(), true) + Kit.mm(4) end
        end
    end
    if #items > 0 and (spec.close or has_goto) then fixed = fixed + Kit.mm(3) end
    local room = w - fixed - (spec.title and Kit.mm(14) or 0)
    local fit = math.floor(room / math.max(n, 1)) - gap
    if fit < side then side = math.max(Kit.mm(11), fit) end
    local top = y + math.floor((h - side) / 2)

    local function put(id, glyph, bx, enabled, picture, tint)
        if picture then local ps = math.floor(side * 0.86)
            require("goreader.ui.icons").draw(bb, picture, bx + math.floor((side - ps) / 2), top + math.floor((side - ps) / 2), ps, Kit.WHITE,
                tint == "light" and Kit.MID or Kit.BLACK)     -- a home-tile picture (wifi, gear), black or light gray
        else Topbar.icon(bb, glyph, bx, top, side, side, enabled) end
        rects[#rects + 1] = { id = id, x = bx, y = y, w = side + gap, h = h, enabled = enabled ~= false }     -- the whole slot is the target
    end

    -- left: Back, Home
    local lx = x + m
    if spec.back then put("back", "back", lx, true); lx = lx + side + gap end
    if has_home then put("home", "home", lx, true); lx = lx + side + gap end

    -- right: Go-to (or a cross), then this page's icons, working from the edge in
    local rx = x + w - m
    local function place_right(item)
        if item.sep then rx = rx - Kit.mm(3); Kit.fill(bb, rx + Kit.mm(1.5), top + Kit.mm(2), 3, side - 2 * Kit.mm(2), Kit.GRAY); return end
        if item.label then
            local px = label_px()
            local tw = Kit.text_width(bb, item.label, px, true)
            rx = rx - tw - Kit.mm(8)                                    -- air on both sides: the icons must not touch it
            Kit.text_left(bb, rx + Kit.mm(4), y + h / 2, item.label, px, Kit.BLACK, true)
            return
        end
        if item.picture and item.chip and item.chip.active then
            -- switched on: a black box with the picture and its name in white
            local px = Topbar.CHIP_PX()
            local tw = Kit.text_width(bb, item.chip.text, px, true)
            local bh = side - Kit.mm(1.5)
            local cw = bh + tw + Kit.mm(3.5)
            rx = rx - cw
            local by = y + math.floor((h - bh) / 2)
            Kit.fill(bb, rx, by, cw, bh, Kit.BLACK)
            local ps = math.floor(bh * 0.78)
            require("goreader.ui.icons").draw(bb, item.picture, rx + Kit.mm(1), by + math.floor((bh - ps) / 2), ps, Kit.BLACK, Kit.WHITE)
            Kit.text_left(bb, rx + bh + Kit.mm(0.6), by + bh / 2, item.chip.text, px, Kit.WHITE, true)
            rects[#rects + 1] = { id = item.id, x = rx - math.floor(gap / 2), y = y, w = cw + gap, h = h, enabled = true }
            rx = rx - gap
            return
        end
        rx = rx - side
        put(item.id, item.glyph or item.id, rx, item.enabled, item.picture, item.tint)
        rx = rx - gap
    end
    if spec.close and has_goto then                     -- both: the board menu stays in the corner, the X moves over, beside it
        place_right({ id = "goto", glyph = "boardmenu" })
        place_right({ id = "close", glyph = "close" })
    elseif spec.close then place_right({ id = "close", glyph = "close" })
    elseif has_goto then place_right({ id = "goto", glyph = "boardmenu" }) end
    local has_icons = false
    for _, it in ipairs(items) do if not it.label and not it.sep then has_icons = true end end
    if has_icons and (spec.close or has_goto) then place_right({ sep = true }) end        -- a line between icons and Go to (not after a bare label)
    for i = #items, 1, -1 do place_right(items[i]) end

    -- the title takes what is left between the two groups
    local avail = rx - lx - Kit.mm(2)
    if spec.title and avail > Kit.mm(12) then
        local px = Kit.mm(spec.title_mm or 5.8)
        local text = Kit.fit(bb, spec.title, px, avail, true)
        if spec.title_left then Kit.text_left(bb, lx + Kit.mm(2), y + h / 2, text, px, Kit.BLACK, true)
        else Kit.text_centered(bb, lx + avail / 2 + Kit.mm(1), y + h / 2, text, px, Kit.BLACK, true) end
    end
    Kit.fill(bb, x, y + h - 2, w, 2, Kit.BLACK)
    table.sort(rects, function(a, b) return a.x < b.x end)                 -- left to right
    return rects
end

-- The same kind of strip along the BOTTOM of a page, for the page's own icons: spread evenly across the width, so each
-- has a wide target under the thumb. `icons` as for paint(); separators are ignored.
function Topbar.paint_bottom(bb, x, y, w, spec)
    local h = Topbar.height()
    local rects = {}
    Kit.fill(bb, x, y, w, h, Kit.WHITE)
    Kit.fill(bb, x, y, w, 2, Kit.BLACK)
    local items = {}
    for _, it in ipairs(spec.icons or {}) do if not it.sep then items[#items + 1] = it end end
    local slot = math.floor(w / math.max(#items, 1))
    for i, it in ipairs(items) do
        local sx = x + (i - 1) * slot
        if it.label then
            local px = label_px()
            Kit.text_centered(bb, sx + slot / 2, y + h / 2 + 1, it.label, px, Kit.BLACK, true)
        else
            Topbar.icon(bb, it.glyph or it.id, sx, y + 2, slot, h - 2, it.enabled, it.badge, it.on)
            rects[#rects + 1] = { id = it.id, x = sx, y = y, w = slot, h = h, enabled = it.enabled ~= false }
        end
    end
    return rects
end

-- Buttons that are drawn as icons, not words, on the Elipsa (by the button's id)
Topbar.ROW_ICON = { first = "first", last = "last", prev = "chevron_left", next = "chevron_right", back10 = "back10",
                    ahead10 = "ahead10", replay5 = "replay5", pass = "flag", flag = "flag", chat = "chat", reload = "refresh", more = "more", __more = "more",
                    tryout = "thought", numbers = "numbers", prev_error = "err_prev", next_error = "err_next", play = "play" }

-- A row of buttons on the Elipsa: the ones with a picture are bare icons (no box), the rest are the usual boxes. Each
-- gets an equal share of the row. `items` are { id, label, style }; "Chat (2)" shows the 2 on the icon, and a
-- "toggle_on" style puts a frame round the icon. Returns the rects { id, x, y, w, h, enabled }.
-- The buttons of a move confirmation, as pictures: cancel is a cross, submit a check mark, submit and next a check mark with an arrow
-- Buttons whose picture has a word under it (the bubble says what it is)
Topbar.ROW_CAPTION = { tryout = "Play out" }

Topbar.CONFIRM_ICON = { cancel = "close", confirm = "check", submit = "check", confirm_next = "check_next" }

function Topbar.icon_row(bb, x, y, w, h, items, map)
    local gap = Kit.dp(4)
    local n = #items
    local bw = math.floor((w - (n - 1) * gap) / n)
    local rects = {}
    for i, it in ipairs(items) do
        local bx = x + (i - 1) * (bw + gap)
        local enabled = it[3] ~= "disabled"
        local glyph = (map or Topbar.ROW_ICON)[it[1]]
        if glyph then
            Topbar.icon(bb, glyph, bx, y, bw, h, enabled, tostring(it[2] or ""):match("%((%d+)%)"), it[3] == "toggle_on",
                        (not map) and Topbar.ROW_CAPTION[it[1]] or nil)
        else
            Kit.button(bb, bx, y, bw, h, it[2], it[3])
        end
        rects[#rects + 1] = { id = it[1], x = bx, y = y, w = bw, h = h, enabled = enabled }
    end
    return rects
end

-- Home and the Go-to menu: close `screen` (its own close() does the tidying and the check that it may close), drop whatever
-- that put up in its place (the list it came from), then run fn. `pre` may refuse before anything closes.
function Topbar.leave(screen, fn, pre)
    if screen.closed then return end
    if pre and pre() == false then return end
    local UIManager = require("ui/uimanager")
    local before = {}
    for _, w in ipairs(UIManager._window_stack or {}) do if w.widget then before[w.widget] = true end end
    screen:close()
    if not screen.closed then return end                  -- it stayed open (for instance, notes could not be saved)
    local added = {}
    for _, w in ipairs(UIManager._window_stack or {}) do
        if w.widget and not before[w.widget] and w.widget ~= screen then added[#added + 1] = w.widget end
    end
    for _, widget in ipairs(added) do widget.closed = true; UIManager:close(widget) end
    if fn then Kit.safe(fn) end
end

-- ---------------------------------------------------------------------------
-- Sections (Dragon Go Server, OGS)
--   A page of a section has `section = { layer = fn() -> tiles, connected = fn() }`: a Wi-Fi switch in its top strip, and the
--   section's own tiles in the corner menu, with an arrow on to GOReader's main menu. `connected` (optional) is what the page
--   does when the reader has switched Wi-Fi on from it and the connection is up.
-- ---------------------------------------------------------------------------

local function env() return require("goreader.app.env") end

-- The icons a section page has in its top strip (nil on other pages)
function Topbar.section_icons(screen)
    if not screen.section then return nil end
    return { { id = "wifi", picture = "wifi", tint = (not env().wifi_on()) and "light" or nil } }      -- black: on; gray: off
end

-- Wi-Fi came up or went down: the icon is drawn again, and the page does what it was waiting to do
function Topbar.network_changed(screen)
    if screen.closed or not screen.section then return end
    require("ui/uimanager"):setDirty(screen, "ui")
    if screen.wifi_asked and env().is_online() then
        screen.wifi_asked = nil
        if screen.section.connected then Kit.safe(screen.section.connected) end
    end
end

function Topbar.tap_wifi(screen)
    screen.wifi_asked = not env().wifi_on()
    env().safe("wi-fi", function() env().toggle_wifi(function() Topbar.network_changed(screen) end) end)
    require("ui/uimanager"):setDirty(screen, "ui")
end

-- KOReader tells every window when the connection comes and goes: a section page draws its switch again
function Topbar.network_handlers(class)
    class.onNetworkConnected = function(self) Topbar.network_changed(self) end
    class.onNetworkDisconnected = function(self) Topbar.network_changed(self) end
end

-- GOReader's own pages (not its home tiles), which can lie on top of one another once a section menu has opened one
local PAGES = { goreader_grid = true, goreader_listscreen = true, goreader_messageview = true, goreader_gamescreen = true,
                goreader_reviewscreen = true, goreader_tryoutscreen = true }

--[[ Close every page that is up, topmost first, the way Back would have (so each tidies up), before going somewhere else
     altogether. Returns false when a page would not close (its notes could not be saved). ]]
function Topbar.close_pages()
    local UIManager = require("ui/uimanager")
    local tried = {}
    for _ = 1, 16 do
        local page
        local stack = UIManager._window_stack or {}
        for i = #stack, 1, -1 do
            local w = stack[i].widget
            if w and PAGES[w.name] and not w.closed and not tried[w] then page = w; break end
        end
        if not page then return true end
        tried[page] = true
        if page.name == "goreader_grid" then page:_going(function() end)
        elseif page.name == "goreader_messageview" then page:close(function() end)
        elseif page._leave then page:_leave(nil)
        else Topbar.leave(page, nil) end
        if not page.closed then return false end
    end
    return true
end

-- The main menu's tiles, reached from a section's menu: going to one of them closes every section page first
local function closing_all(tiles)
    local out = {}
    for i, t in ipairs(tiles) do
        local copy = {}
        for k, v in pairs(t) do copy[k] = v end
        if t.children then copy.children = closing_all(t.children)
        elseif not t.stay then copy.run = function() if Topbar.close_pages() then t.run() end end end
        out[i] = copy
    end
    return out
end

-- The tiles the corner menu shows on a page: the section's own with an arrow to the rest, else the home screen's
function Topbar.menu_tiles(section)
    local tiles = Topbar.hooks.menu and Topbar.hooks.menu() or {}
    if not (section and section.layer) then return tiles end
    local own = {}
    for _, t in ipairs(section.layer()) do own[#own + 1] = t end
    if #tiles > 0 then own[#own + 1] = { label = "GOReader", glyph = "forward", children = closing_all(tiles) } end
    return own
end

-- The menu: the home screen's tiles in a small panel under the icon (ui/menutiles.lua); without them, a list: Home, then every
-- place GOReader can go. `leave(fn)` closes the page showing and then runs fn.
function Topbar.goto_menu(leave, section)
    local tiles = Topbar.menu_tiles(section)
    if #tiles > 0 then
        require("ui/uimanager"):show(require("goreader.ui.menutiles"):new{ items = tiles, leave = leave })
        return
    end
    local list = Topbar.hooks.destinations and Topbar.hooks.destinations() or {}
    local choices = {}
    for i, d in ipairs(list) do choices[#choices + 1] = { i, d.label } end
    if #choices == 0 then return end
    require("goreader.app.env").choice_dialog("Go to", choices, function(i)
        local d = i and list[i]
        if d then leave(d.run) end
    end)
end

return Topbar

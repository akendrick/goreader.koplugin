--[[
    goreader/ui/kit.lua - drawing helpers shared by every GOReader screen.

    * One sans-serif font everywhere (Noto Sans, falling back).
    * Sizes are given in PIXELS. KOReader multiplies the size passed to
      Font:getFace() by the screen density, so they are converted here.
    * Buttons with clear states (normal, primary, danger, disabled, pressed).
--]]

local Font       = require("ui/font")
local RenderText = require("ui/rendertext")
local Blitbuffer = require("ffi/blitbuffer")
local Screen     = require("device").screen
local DeviceProfile = require("goreader.app.device_profile")      -- pure data and arithmetic, no screens

local Kit = {}

Kit.WHITE = Blitbuffer.COLOR_WHITE
Kit.BLACK = Blitbuffer.COLOR_BLACK
Kit.GRAY  = Blitbuffer.Color8(0x80)
Kit.DARK  = Blitbuffer.Color8(0x44)
Kit.MID   = Blitbuffer.Color8(0xAA)
Kit.LIGHT = Blitbuffer.Color8(0xDD)
Kit.PALE  = Blitbuffer.Color8(0xF0)
Kit.FADE  = Blitbuffer.Color8(0xCC)
-- a stone that is NOT part of the game (a variation, a move being tried): grey, so it cannot be mistaken for a real one
Kit.TRIED_DARK  = Blitbuffer.Color8(0x44)       -- "Black": a dark grey stone
Kit.TRIED_LIGHT = Blitbuffer.Color8(0xEE)       -- "White": very light grey ...
Kit.TRIED_LINE  = Blitbuffer.Color8(0x44)       -- ... with a dark grey line round it
Kit.ZEBRA = Blitbuffer.Color8(0xF5)           -- the light bands of a striped list: very light, so boards stand out on it
-- While a move is being confirmed the board is only SLIGHTLY dimmed: ink at 80% black
Kit.FADE_INK = Blitbuffer.Color8(0x33)

-- ---------------------------------------------------------------------------
-- Fonts
-- ---------------------------------------------------------------------------

local REGULAR = { "NotoSans-Regular.ttf", "DejaVuSans.ttf", "cfont" }
local BOLD    = { "NotoSans-Bold.ttf", "DejaVuSans-Bold.ttf", "tfont" }
local cache = {}

local function density() return Screen:scaleBySize(100) / 100 end
Kit.density = density

function Kit.face(px, bold)
    local pt = math.max(6, math.floor(px / density() + 0.5))
    local key = (bold and "b" or "r") .. pt
    if cache[key] then return cache[key] end
    for _, name in ipairs(bold and BOLD or REGULAR) do
        local ok, face = pcall(Font.getFace, Font, name, pt)
        if ok and face then cache[key] = face; return face end
    end
end

-- Screen pixels for a size designed for a ~160 dpi screen
function Kit.dp(n) return Screen:scaleBySize(n) end

-- ---------------------------------------------------------------------------
-- Physical sizes (millimetres), for screens whose density differs a lot from the Forma's.
-- Pixel sizes look 32 % larger on the Elipsa 2E (227 dpi) than on the Forma (300 dpi) and dp sizes scale in their own
-- way, so the Elipsa screens ask for what they mean: "a button 9 mm tall". The Forma screens do not use these.
-- ---------------------------------------------------------------------------

Kit.MM_FALLBACK = 160 / 25.4          -- pixels per mm when the density is not known (a ~160 dpi screen)
Kit.MIN_TOUCH_MM = 8                  -- the smallest comfortable height for a button, for finger and pen

function Kit.px_per_mm()
    local p = DeviceProfile.current()
    return (p and p.px_per_mm) or Kit.MM_FALLBACK
end
function Kit.mm(n) return math.floor(n * Kit.px_per_mm() + 0.5) end           -- millimetres to pixels
function Kit.to_mm(px) return px / Kit.px_per_mm() end                         -- pixels to millimetres
function Kit.at_least_mm(px, mm) return math.max(px, Kit.mm(mm)) end            -- never smaller than `mm` millimetres
function Kit.touch_px(px) return Kit.at_least_mm(px, Kit.MIN_TOUCH_MM) end      -- a button height that is easy to hit
function Kit.face_mm(mm, bold) return Kit.face(Kit.mm(mm), bold) end           -- a font whose size is `mm` millimetres

-- ---------------------------------------------------------------------------
-- Text
-- ---------------------------------------------------------------------------

function Kit.text_width(bb, text, px, bold)
    local face = Kit.face(px, bold)
    if not face then return #text * px * 0.55 end
    local t = RenderText:sizeUtf8Text(0, bb:getWidth(), face, text, false, bold and true or false)
    return t and t.x or (#text * px * 0.55)
end

-- Cut `text` with an ellipsis so that it fits in max_w pixels
function Kit.fit(bb, text, px, max_w, bold)
    if Kit.text_width(bb, text, px, bold) <= max_w then return text end
    local t = text
    while #t > 1 do
        -- drop one UTF-8 character
        local cut = #t
        while cut > 1 and t:byte(cut) >= 0x80 and t:byte(cut) < 0xC0 do cut = cut - 1 end
        t = t:sub(1, cut - 1)
        if Kit.text_width(bb, t .. "…", px, bold) <= max_w then return t .. "…" end
    end
    return "…"
end

function Kit.text_centered(bb, cx, cy, text, px, color, bold)
    local face = Kit.face(px, bold)
    if not face then return end
    local w = Kit.text_width(bb, text, px, bold)
    RenderText:renderUtf8Text(bb, math.floor(cx - w / 2), math.floor(cy + px * 0.36), face, text,
        false, bold and true or false, color or Kit.BLACK)
end

-- Left-aligned, vertically centred on cy; shortened to max_w when given
function Kit.text_left(bb, x, cy, text, px, color, bold, max_w)
    local face = Kit.face(px, bold)
    if not face then return end
    if max_w then text = Kit.fit(bb, text, px, max_w, bold) end
    RenderText:renderUtf8Text(bb, math.floor(x), math.floor(cy + px * 0.36), face, text,
        false, bold and true or false, color or Kit.BLACK)
end

function Kit.text_right(bb, right, cy, text, px, color, bold, max_w)
    if max_w then text = Kit.fit(bb, text, px, max_w, bold) end
    local w = Kit.text_width(bb, text, px, bold)
    Kit.text_left(bb, right - w, cy, text, px, color, bold)
end

--[[ Word-wrap `text` to max_w pixels. Returns a list of lines (explicit
     newlines are kept). Words longer than a line are broken. ]]
function Kit.wrap(bb, text, px, max_w, bold)
    local lines = {}
    for para in (tostring(text) .. "\n"):gmatch("([^\n]*)\n") do
        if para == "" then lines[#lines + 1] = ""
        else
            local line = ""
            for token in para:gmatch("%S+") do
                local word = token
                local try = line == "" and word or (line .. " " .. word)
                if Kit.text_width(bb, try, px, bold) <= max_w then
                    line = try
                else
                    if line ~= "" then lines[#lines + 1] = line end
                    while Kit.text_width(bb, word, px, bold) > max_w and #word > 1 do
                        local cut = #word
                        while cut > 1 and Kit.text_width(bb, word:sub(1, cut), px, bold) > max_w do cut = cut - 1 end
                        while cut > 1 and word:byte(cut + 1) and word:byte(cut + 1) >= 0x80 and word:byte(cut + 1) < 0xC0 do cut = cut - 1 end
                        lines[#lines + 1] = word:sub(1, cut); word = word:sub(cut + 1)
                    end
                    line = word
                end
            end
            lines[#lines + 1] = line
        end
    end
    return lines
end

Kit.safe = require("goreader.ui.safe")

--[[ Draw something upside-down (for a player sitting across the table).
     `fn(tmp)` draws into a temporary buffer w x h with (0,0) at its top-left, as
     if it were an ordinary strip; the result is rotated 180 degrees and copied
     to (x, y). Hit areas drawn this way must be mirrored: see Kit.mirror_rect. ]]
function Kit.flipped(bb, x, y, w, h, fn)
    local tmp = Blitbuffer.new(w, h)
    tmp:paintRect(0, 0, w, h, Kit.WHITE)
    fn(tmp)
    local rot = tmp:rotatedCopy(180)
    bb:blitFrom(rot, math.floor(x), math.floor(y), 0, 0, w, h)
    tmp:free(); rot:free()
end

-- A rectangle drawn in a flipped w x h region at (rx, ry), as it appears on screen
function Kit.mirror_rect(region_x, region_y, region_w, region_h, rx, ry, rw, rh)
    return region_x + region_w - (rx + rw), region_y + region_h - (ry + rh), rw, rh
end

-- ---------------------------------------------------------------------------
-- Boxes and buttons
-- ---------------------------------------------------------------------------

function Kit.fill(bb, x, y, w, h, color) bb:paintRect(math.floor(x), math.floor(y), math.floor(w), math.floor(h), color) end
function Kit.border(bb, x, y, w, h, bw, color) bb:paintBorder(math.floor(x), math.floor(y), math.floor(w), math.floor(h), bw or 1, color or Kit.BLACK) end

--[[ style: "normal" | "primary" (black, white bold label) | "danger" (thick
     border) | "disabled" (grey label, no border) | "toggle_on".
     opts.px label size (default h * 0.40), opts.pressed ]]
function Kit.button(bb, x, y, w, h, label, style, opts)
    opts = opts or {}
    style = style or "normal"
    local px = opts.px or math.floor(h * 0.40)
    if style == "primary" then
        Kit.fill(bb, x, y, w, h, Kit.BLACK)
        Kit.text_centered(bb, x + w / 2, y + h / 2, label, px, Kit.WHITE, true)
    elseif style == "disabled" then
        Kit.fill(bb, x, y, w, h, Kit.PALE)
        Kit.border(bb, x, y, w, h, 1, Kit.LIGHT)
        Kit.text_centered(bb, x + w / 2, y + h / 2, label, px, Kit.MID)
    elseif style == "danger" then
        Kit.fill(bb, x, y, w, h, Kit.WHITE)
        Kit.border(bb, x, y, w, h, 4, Kit.BLACK)
        Kit.text_centered(bb, x + w / 2, y + h / 2, label, px, Kit.BLACK, true)
    elseif style == "toggle_on" then
        Kit.fill(bb, x, y, w, h, Kit.DARK)
        Kit.text_centered(bb, x + w / 2, y + h / 2, label, px, Kit.WHITE)
    else
        Kit.fill(bb, x, y, w, h, opts.pressed and Kit.MID or Kit.LIGHT)
        Kit.border(bb, x, y, w, h, 2, Kit.DARK)
        Kit.text_centered(bb, x + w / 2, y + h / 2, label, px, Kit.BLACK)
    end
end

-- Equal-width buttons in a row. items = { {id, label, style}, ... }.
-- Returns the hit rectangles { id, x, y, w, h }.
function Kit.button_row(bb, x, y, w, h, items, gap)
    gap = gap or Kit.dp(8)
    local n = #items
    local bw = math.floor((w - (n - 1) * gap) / n)
    local rects = {}
    for i, it in ipairs(items) do
        local bx = x + (i - 1) * (bw + gap)
        Kit.button(bb, bx, y, bw, h, it[2], it[3])
        rects[#rects + 1] = { id = it[1], x = bx, y = y, w = bw, h = h, enabled = it[3] ~= "disabled" }
    end
    return rects
end

-- Is the point inside the rectangle { x, y, w, h }? (a missing rectangle: no)
function Kit.inside(r, px, py)
    return r ~= nil and r ~= false and px >= r.x and px < r.x + r.w and py >= r.y and py < r.y + r.h
end

function Kit.hit(rects, px, py)
    for _, r in ipairs(rects or {}) do
        if Kit.inside(r, px, py) then return r end
    end
end

function Kit.clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

return Kit

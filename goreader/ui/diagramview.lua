--[[
    goreader/ui/diagramview.lua - an interactive Go book diagram.

    Opens over the page where a diagram was tapped. A replay diagram shows
    the slider and the < > ▶ buttons like the original book; a quiz diagram
    lets you tap your answer on the board and the book's own replies follow.
    Only the board and the buttons are redrawn on a change (partial refresh).

        UIManager:show(DiagramView:new{ spec = spec, top = y_of_diagram })
--]]

local InputContainer = require("ui/widget/container/inputcontainer")
local GestureRange   = require("ui/gesturerange")
local UIManager      = require("ui/uimanager")
local Geom           = require("ui/geometry")
local Font           = require("ui/font")
local RenderText     = require("ui/rendertext")
local Blitbuffer     = require("ffi/blitbuffer")
local Screen         = require("device").screen
local Gobooks        = require("goreader.book.gobooks")
local safe           = require("goreader.ui.safe")

local DiagramView = InputContainer:extend{
    name = "goreader_diagramview",
    spec = nil,
    top = nil,                    -- screen y where the diagram was (optional)
    on_close = nil,               -- function() called after closing
    easy_close = false,           -- also close on a tap outside the diagram or a swipe, like other popups
    on_note = nil,                -- function(frame): keep this diagram, at this move, as a Go Note
    reply_delay = 0.4,            -- seconds, as in the book
    autoplay_delay = 1.0,
}

local WHITE, BLACK = Blitbuffer.COLOR_WHITE, Blitbuffer.COLOR_BLACK
local C_GRAY  = Blitbuffer.Color8(0x80)
local C_DARK  = Blitbuffer.Color8(0x44)
local C_LIGHT = Blitbuffer.Color8(0xDD)

-- Book colour names -> e-ink greys
local COLOURS = {
    black = BLACK, white = WHITE, gray = C_GRAY, grey = C_GRAY,
    green = Blitbuffer.Color8(0x30), red = Blitbuffer.Color8(0x50),
}
local function colour(name, default)
    if not name or name == "none" then return default end
    return COLOURS[name:lower()] or default
end

-- ---------------------------------------------------------------------------
-- Layout (pure arithmetic, also used by tests)
-- ---------------------------------------------------------------------------

--[[ Where everything goes, relative to the widget's top-left.
     input: sw, sh (screen), spec, top (preferred y), pad, button_h ]]
function DiagramView.layout(sw, sh, spec, top, pad, button_h, side)
    pad = pad or 16
    side = side or 0                                    -- a strip each side of the board for a chevron that steps back / forward (the Elipsa)
    button_h = button_h or 72
    local caption_h = (spec.caption and spec.caption ~= "") and 44 or 0
    local slider_h = (spec.kind == "replay") and 48 or 0
    local width = sw
    local board_w = width - 2 * pad - 2 * side
    local scale = board_w / spec.width
    local board_h = math.floor(spec.height * scale)
    -- keep the board within about 62% of the screen height
    local max_h = math.floor(sh * 0.62)
    if board_h > max_h then
        scale = max_h / spec.height
        board_h = max_h
        board_w = math.floor(spec.width * scale)
    end
    local height = pad + caption_h + board_h + pad + slider_h + button_h + pad * 6   -- the extra covers the page's own caption
    local y = top and math.max(0, math.min(top, sh - height)) or math.floor((sh - height) / 2)
    local bx = math.floor((width - board_w) / 2)
    local r = {
        x = 0, y = y, w = width, h = height, scale = scale, side = side,
        caption = { x = pad, y = pad, w = width - 2 * pad, h = caption_h },
        board = { x = bx, y = pad + caption_h, w = board_w, h = board_h },
    }
    local cy = pad + caption_h + board_h + pad
    if slider_h > 0 then r.slider = { x = pad, y = cy, w = width - 2 * pad, h = slider_h }; cy = cy + slider_h end
    r.buttons_y, r.button_h = cy, button_h
    return r
end

-- Button rows: list of { id, label } for the diagram kind
function DiagramView.buttons_for(kind)
    if kind == "replay" then
        if require("goreader.app.device_profile").large() then
            -- the Elipsa, left to right: back to the start, back one move, (Note), close, play, and Next move at the
            -- right-hand end, where the thumb rests when the reader is held in both hands
            return { { "start", "|<" }, { "prev", "<" }, { "close", "✕" }, { "play", "▶" }, { "next", ">" } }
        end
        return { { "start", "|<" }, { "prev", "<" }, { "next", ">" }, { "play", "▶" }, { "close", "✕" } }
    end
    return { { "reset", "Reset" }, { "close", "✕" } }
end

-- Frame number for a tap at x on the slider
function DiagramView.slider_frame(x, slider, max)
    local f = (x - slider.x) / slider.w
    f = math.max(0, math.min(1, f))
    return math.floor(f * max + 0.5)
end

-- ---------------------------------------------------------------------------
-- Widget
-- ---------------------------------------------------------------------------

function DiagramView:init()
    local spec = assert(self.spec, "a diagram spec is required")
    self.diagram = Gobooks.Diagram.new(spec)
    if spec.kind == "replay" then self.diagram:to_start() end    -- the book's tap starts from move 0
    self.sw, self.sh = Screen:getWidth(), Screen:getHeight()
    local side = 0
    if spec.kind == "replay" and require("goreader.app.device_profile").large() then
        local ok, Env = pcall(require, "goreader.app.env")
        if not ok or Env.side_move_on() then side = Screen:scaleBySize(14) end             -- Settings > Board-side moves
    end
    self.lay = DiagramView.layout(self.sw, self.sh, spec, self.top, Screen:scaleBySize(8), Screen:scaleBySize(36), side)
    self.dimen = Geom:new{ x = 0, y = self.lay.y, w = self.lay.w, h = self.lay.h }
    local range = self.dimen
    if self.easy_close then range = Geom:new{ x = 0, y = 0, w = self.sw, h = self.sh } end
    self.ges_events = { Tap = { GestureRange:new{ ges = "tap", range = range } } }
    if self.easy_close then self.ges_events.Swipe = { GestureRange:new{ ges = "swipe", range = range } } end
    self.key_events = {
        Close = { { "Back" } },
        Next = { { { "RPgFwd", "LPgFwd", "Right" } }, event = "NavKey", args = "next" },
        Prev = { { { "RPgBack", "LPgBack", "Left" } }, event = "NavKey", args = "prev" },
    }
    self.playing = false
    self._buttons = DiagramView.buttons_for(spec.kind)
    if self.on_note then       -- the Elipsa: between Back and Cancel; the Forma, as before, before the last button
        local large = spec.kind == "replay" and require("goreader.app.device_profile").large()
        table.insert(self._buttons, large and 3 or #self._buttons, { "note", "Note" })
    end
end

function DiagramView:getSize() return self.dimen end

-- -- drawing helpers -------------------------------------------------------

local function line(bb, x1, y1, x2, y2, w, c)
    w = math.max(1, math.floor(w + 0.5))
    if x1 == x2 then
        bb:paintRect(math.floor(x1 - w / 2 + 0.5), math.floor(math.min(y1, y2) + 0.5), w, math.floor(math.abs(y2 - y1) + 0.5) + 1, c)
    elseif y1 == y2 then
        bb:paintRect(math.floor(math.min(x1, x2) + 0.5), math.floor(y1 - w / 2 + 0.5), math.floor(math.abs(x2 - x1) + 0.5) + 1, w, c)
    else                                                       -- diagonal: step along the longer axis
        local dx, dy = x2 - x1, y2 - y1
        local n = math.max(math.abs(dx), math.abs(dy))
        for i = 0, n do
            local t = n == 0 and 0 or i / n
            bb:paintRect(math.floor(x1 + dx * t - w / 2 + 0.5), math.floor(y1 + dy * t - w / 2 + 0.5), w, w, c)
        end
    end
end

-- Font:getFace() multiplies the size it is given by the screen density, so a
-- size in pixels has to be divided by that factor first.
local SANS = { "NotoSans-Regular.ttf", "DejaVuSans.ttf", "cfont" }
local face_cache = {}
local function sans_face(px)
    local factor = Screen:scaleBySize(100) / 100
    local pt = math.max(6, math.floor(px / factor + 0.5))
    if face_cache[pt] then return face_cache[pt] end
    for _, name in ipairs(SANS) do
        local ok, face = pcall(Font.getFace, Font, name, pt)
        if ok and face then face_cache[pt] = face; return face end
    end
end
DiagramView.sans_face = sans_face

-- Centre `text` on (cx, cy); `px` is the font size in pixels
local function text_centered(bb, cx, cy, text, px, c)
    local face = sans_face(px)
    if not face then return end
    local tw = RenderText:sizeUtf8Text(0, bb:getWidth(), face, text, false, false)
    local width = tw and tw.x or (#text * px * 0.55)
    RenderText:renderUtf8Text(bb, math.floor(cx - width / 2), math.floor(cy + px * 0.36), face, text, false, false, c)
end

-- Draw the diagram's current frame into rect (bx, by) at `scale`
function DiagramView:_paint_diagram(bb, bx, by)
    local s = self.lay.scale
    for _, o in ipairs(self.diagram:ops()) do
        if o.op == "line" then
            line(bb, bx + o.x1 * s, by + o.y1 * s, bx + o.x2 * s, by + o.y2 * s, (o.sw or 1) * s, colour(o.color, BLACK))
        elseif o.op == "circle" then
            local cx, cy, r = bx + o.cx * s, by + o.cy * s, o.r * s
            local stroke, fill = colour(o.stroke), colour(o.fill)
            if stroke then bb:paintCircle(math.floor(cx + 0.5), math.floor(cy + 0.5), math.floor(r + 0.5), stroke) end
            if fill then
                local inner = r - ((stroke and o.sw or 0) * s)
                if inner > 0.5 then bb:paintCircle(math.floor(cx + 0.5), math.floor(cy + 0.5), math.floor(inner + 0.5), fill) end
            end
        elseif o.op == "rect" then
            local stroke = colour(o.stroke)
            if stroke then bb:paintBorder(math.floor(bx + o.x * s), math.floor(by + o.y * s),
                math.floor(o.w * s), math.floor(o.h * s), math.max(1, math.floor((o.sw or 1) * s)), stroke) end
        elseif o.op == "text" then
            text_centered(bb, bx + o.x * s, by + o.y * s, o.text, (o.size or 16) * Gobooks.LABEL_SCALE * s, colour(o.color, BLACK))
        end
    end
end

function DiagramView:_paint_controls(bb, x, y)
    local lay, spec = self.lay, self.spec
    local cy = y + lay.buttons_y
    if lay.slider then
        local sl = lay.slider
        local ty = y + sl.y + math.floor(sl.h / 2)
        bb:paintRect(x + sl.x, ty - 2, sl.w, 4, C_LIGHT)
        local max = self.diagram:max()
        local fx = x + sl.x + (max > 0 and math.floor(sl.w * self.diagram.frame / max) or 0)
        bb:paintRect(x + sl.x, ty - 2, fx - (x + sl.x), 4, C_DARK)
        bb:paintCircle(fx, ty, math.floor(sl.h / 3), BLACK)
        bb:paintCircle(fx, ty, math.floor(sl.h / 3) - 3, WHITE)
        text_centered(bb, x + sl.x + sl.w - 40, ty - sl.h / 2 + 6, self.diagram.frame .. "/" .. max, 22, C_GRAY)
    end
    local n = #self._buttons
    local gap = Screen:scaleBySize(6)
    local bw = math.floor((lay.w - 2 * Screen:scaleBySize(8) - (n - 1) * gap) / n)
    self._button_rects = {}
    for i, b in ipairs(self._buttons) do
        local bx = x + Screen:scaleBySize(8) + (i - 1) * (bw + gap)
        local label = b[2]
        if b[1] == "play" and self.playing then label = "⏸" end
        bb:paintRect(bx, cy, bw, lay.button_h, C_LIGHT)
        bb:paintBorder(bx, cy, bw, lay.button_h, 1, C_GRAY)
        text_centered(bb, bx + bw / 2, cy + lay.button_h / 2, label, lay.button_h * 0.45, BLACK)
        self._button_rects[#self._button_rects + 1] = { id = b[1], x = bx, y = cy, w = bw, h = lay.button_h }
    end
end

-- Light grey chevrons at the sides of a replay diagram (the Elipsa): a tap on that side steps back or forward one move
function DiagramView:_paint_sides(bb, x, oy)
    local lay = self.lay
    if (lay.side or 0) <= 0 or self.spec.kind ~= "replay" then return end
    local Topbar = require("goreader.ui.topbar")
    local g = math.min(lay.board.x - 4, math.floor(lay.side * 0.8))
    if g < 10 then return end
    local cy = oy + lay.board.y + math.floor((lay.board.h - g) / 2)
    local grey = Blitbuffer.Color8(0xAA)
    if self.diagram.frame > 0 then Topbar.glyph(bb, "chevron_left", x + math.floor((lay.board.x - g) / 2), cy, g, grey) end
    if self.diagram.frame < self.diagram:max() then
        local rx = lay.board.x + lay.board.w
        Topbar.glyph(bb, "chevron_right", x + rx + math.floor((lay.w - rx - g) / 2), cy, g, grey)
    end
end

function DiagramView:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, self.lay.y
    local lay = self.lay
    local oy = self.lay.y
    bb:paintRect(x, oy, lay.w, lay.h, WHITE)
    bb:paintBorder(x, oy, lay.w, lay.h, 2, BLACK)
    if lay.caption.h > 0 then
        text_centered(bb, x + lay.w / 2, oy + lay.caption.y + lay.caption.h / 2, self.spec.caption, 32, C_DARK)
    end
    self:_paint_diagram(bb, x + lay.board.x, oy + lay.board.y)
    self:_paint_sides(bb, x, oy)
    self:_paint_controls(bb, x, oy)
end

-- -- actions ---------------------------------------------------------------

--[[ How a change is drawn. The Forma: the fast "ui" refresh, as always. The Elipsa (large layout): a full-size board changes
     many stones at once, and the fast refresh leaves parts of the board half drawn, so it asks for "partial" (a better picture)
     and, every Nth change (Settings > Game play > Screen refresh, 10 to begin with; 0 = never), a flashing refresh of the board
     to clear the ghosts. ]]
function DiagramView.refresh_mode(self)
    if not require("goreader.app.device_profile").large() then return "ui" end
    local n = 10
    local ok, v = pcall(function() return require("goreader.app.env").settings():get("view.ogs_refresh_every") end)
    if ok and type(v) == "number" then n = v end
    self._changes = (self._changes or 0) + 1
    if n >= 1 and self._changes >= n then self._changes = 0; return "full" end
    return "partial"
end

function DiagramView:refresh(region)
    UIManager:setDirty(self, DiagramView.refresh_mode(self), region or self.dimen)
end

function DiagramView:_board_region()
    return Geom:new{ x = self.lay.board.x, y = self.lay.y + self.lay.board.y, w = self.lay.board.w, h = self.lay.board.h }
end

function DiagramView:_controls_region()
    return Geom:new{ x = 0, y = self.lay.y + self.lay.buttons_y - (self.lay.slider and self.lay.slider.h or 0),
                     w = self.lay.w, h = self.lay.button_h + (self.lay.slider and self.lay.slider.h or 0) }
end

function DiagramView:stop_autoplay()
    if self.playing then
        self.playing = false
        UIManager:unschedule(self._autoplay_step)
    end
end

function DiagramView:_schedule_autoplay()
    self._autoplay_step = self._autoplay_step or function()
        if not self.playing then return end
        if self.diagram.frame >= self.diagram:max() then
            self.playing = false
            self:refresh(self:_controls_region())
            return
        end
        self.diagram:set(self.diagram.frame + 1)
        self:refresh()
        UIManager:scheduleIn(self.autoplay_delay, self._autoplay_step)
    end
    UIManager:scheduleIn(self.autoplay_delay, self._autoplay_step)
end

function DiagramView:do_button(id)
    local d = self.diagram
    if id == "close" then return self:close() end
    if id == "note" then
        local frame, keep = d.frame, self.on_note
        self:close()
        keep(frame)
        return true
    end
    if id == "play" then
        if self.playing then self:stop_autoplay()
        else
            if d.frame >= d:max() then d:to_start() end
            self.playing = true
            self:_schedule_autoplay()
        end
        self:refresh()
        return true
    end
    self:stop_autoplay()
    if id == "next" then d:next() elseif id == "prev" then d:prev()
    elseif id == "start" or id == "reset" then d:to_start() end
    self:refresh()
    return true
end

function DiagramView:do_board_tap(px, py)
    local lay = self.lay
    local vx, vy = (px - lay.board.x) / lay.scale, (py - (lay.y + lay.board.y)) / lay.scale
    local r = self.diagram:tap(vx, vy)
    if r.replies then
        local reply = r.replies[math.random(#r.replies)]
        UIManager:scheduleIn(self.reply_delay, function()
            self.diagram:apply(reply)
            self:refresh(self:_board_region())
        end)
    end
    self:refresh(self:_board_region())
end

function DiagramView:onTap(_, ges)
    local p = ges.pos
    local lay = self.lay
    local rel_y = p.y - lay.y
    if self.easy_close and (rel_y < 0 or rel_y >= lay.h) then return self:close() end        -- outside the diagram
    -- the side of a replay diagram (the Elipsa): one move back or forward
    if (lay.side or 0) > 0 and self.spec.kind == "replay" and rel_y >= lay.board.y and rel_y < lay.board.y + lay.board.h
       and (p.x < lay.board.x or p.x >= lay.board.x + lay.board.w) then
        return self:do_button(p.x < lay.board.x and "prev" or "next")
    end
    -- board
    if p.x >= lay.board.x and p.x < lay.board.x + lay.board.w and rel_y >= lay.board.y and rel_y < lay.board.y + lay.board.h then
        if self.spec.kind == "quiz" then self:do_board_tap(p.x, p.y) end
        return true
    end
    -- slider
    if lay.slider and rel_y >= lay.slider.y and rel_y < lay.slider.y + lay.slider.h then
        self:stop_autoplay()
        self.diagram:set(DiagramView.slider_frame(p.x, lay.slider, self.diagram:max()))
        self:refresh()
        return true
    end
    -- buttons
    for _, b in ipairs(self._button_rects or {}) do
        if p.x >= b.x and p.x < b.x + b.w and p.y >= b.y and p.y < b.y + b.h then
            return self:do_button(b.id)
        end
    end
    return true
end

-- A swipe puts the diagram away (not one along the slider, where a finger may be dragging)
function DiagramView:onSwipe(_, ges)
    local sl, y = self.lay.slider, ges.pos.y - self.lay.y
    if sl and y >= sl.y and y < sl.y + sl.h then return true end
    return self:close()
end

-- The physical page-turn buttons step the diagram like the on-screen ones
function DiagramView:onNavKey(dir)
    if dir == "next" or dir == "prev" then return self:do_button(dir) end
    return true
end

function DiagramView:onClose() return self:close() end

function DiagramView:close()
    self:stop_autoplay()
    UIManager:close(self)
    UIManager:setDirty("all", require("goreader.app.device_profile").large() and "partial" or "ui")      -- repaint the page under us
    if self.on_close then safe(self.on_close) end
    return true
end

return DiagramView

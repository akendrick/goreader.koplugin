--[[
    goreader/ui/noteview.lua - one note of the Go Notes Book, full screen: where it is from, the quoted text,
    typed text, the diagram (playable) and an area to write in with the pen. "Save" keeps the note and says so; it is
    also kept by itself shortly after writing and on leaving, so nothing is lost by not pressing it.

    The pen writes; a finger never does. KOReader hands pen events to one listener before it looks for taps:
    this screen takes that place while it is open and gives it back when it closes.

        UIManager:show(NoteView:new{ entry = e, notebook = nb, fresh = bool, on_open_book = fn(entry),
                                     edit_text = fn(initial, cb), edit_topics = fn(entry, done), on_close = fn })
--]]

local InputContainer = require("ui/widget/container/inputcontainer")
local GestureRange   = require("ui/gesturerange")
local UIManager      = require("ui/uimanager")
local Geom           = require("ui/geometry")
local Device         = require("device")
local Kit            = require("goreader.ui.kit")
local Gobooks        = require("goreader.book.gobooks")
local Notebook       = require("goreader.core.notebook")

local Screen = Device.screen

local PEN, ERASER, SIDE_BUTTON = 1, 2, 3

local NoteView = InputContainer:extend{
    name = "goreader_noteview", covers_fullscreen = true,
    entry = nil, notebook = nil, fresh = false,
    on_open_book = nil, edit_text = nil, edit_topics = nil, on_close = nil,
}

-- ---------------------------------------------------------------------------
-- Pen geometry (pure)
-- ---------------------------------------------------------------------------

-- The pen reports positions as the glass is wired; turn them the way the screen is turned
function NoteView.rotate(x, y, rotation, w, h)
    if rotation == 1 then return w - y, x end
    if rotation == 2 then return w - x, h - y end
    if rotation == 3 then return y, h - x end
    return x, y
end

-- Remove every stroke passing within `r` (fractions of the area, x and y) of a point. True if any went.
function NoteView.erase(strokes, fx, fy, rx, ry)
    local gone = false
    for i = #strokes, 1, -1 do
        for _, p in ipairs(strokes[i]) do
            local dx, dy = (p[1] - fx) / rx, (p[2] - fy) / ry
            if dx * dx + dy * dy <= 1 then table.remove(strokes, i); gone = true; break end
        end
    end
    return gone
end

local function round(v) return math.floor(v * 10000 + 0.5) / 10000 end

-- ---------------------------------------------------------------------------
-- Widget
-- ---------------------------------------------------------------------------

function NoteView:init()
    self.sw, self.sh = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.sw, h = self.sh }
    self.ges_events = { Tap = { GestureRange:new{ ges = "tap", range = self.dimen } } }
    self.key_events = { Close = { { "Back" } } }
    self.erasing, self.expanded, self.rects = false, false, {}
    local d = self.entry.diagram
    if d and d.xml then
        local ok, spec = pcall(Gobooks.parse_figure, d.xml)
        if ok and spec then
            self.diagram = Gobooks.Diagram.new(spec)
            self.diagram:set(d.frame or 0)
        end
    end
    self:_attach_pen()
end

function NoteView:getSize() return self.dimen end

-- -- the pen ------------------------------------------------------------------

function NoteView:_attach_pen()
    local input = Device.input
    if not (input and input.registerStylusCallback) then return end
    self._previous_pen = input.stylus_callback
    self._pen_attached = true
    input:registerStylusCallback(function(_, slot) return self:onStylus(slot) end)
end

function NoteView:_detach_pen()
    if not self._pen_attached then return end
    self._pen_attached = false
    local input = Device.input
    if self._previous_pen then input:registerStylusCallback(self._previous_pen)
    else input:unregisterStylusCallback() end
end

-- Is something (a text box, the keyboard) on top? Then the pen belongs to it.
function NoteView:_covered()
    if not UIManager.getTopmostVisibleWidget then return false end
    local top = UIManager:getTopmostVisibleWidget()
    return top ~= nil and top ~= self
end

local inside = Kit.inside

--[[ One pen event. Returns true to keep it from being read as a tap or swipe: only for strokes that began in
     the writing area. Elsewhere the pen presses buttons like a finger. ]]
function NoteView:onStylus(slot)
    if self:_covered() then return false end
    local down = slot.id and slot.id >= 0
    if not down then
        local was = self.pen
        self.pen, self.pen_outside = nil, false
        if was then self:_end_stroke(was) end
        return was ~= nil
    end
    if self.pen_outside or not (slot.x and slot.y) then return self.pen ~= nil end
    local rotation = Screen.getRotationMode and Screen:getRotationMode() or 0
    local x, y = NoteView.rotate(slot.x, slot.y, rotation, self.sw, self.sh)
    local a = self.ink
    if not self.pen then
        if not inside(a, x, y) then self.pen_outside = true; return false end
        self.pen = { erase = self.erasing or slot.tool == ERASER or slot.tool == SIDE_BUTTON, points = {} }
    end
    x, y = math.max(a.x, math.min(a.x + a.w - 1, x)), math.max(a.y, math.min(a.y + a.h - 1, y))
    local fx, fy = (x - a.x) / a.w, (y - a.y) / a.h
    if self.pen.erase then
        local r = Kit.dp(14)
        if NoteView.erase(self.entry.strokes, fx, fy, r / a.w, r / a.h) then
            self.changed = true
            self:refresh()
        end
        return true
    end
    local last = self.pen.last
    if last and math.abs(x - last.x) < 2 and math.abs(y - last.y) < 2 then return true end
    self.pen.points[#self.pen.points + 1] = { round(fx), round(fy) }
    self:_draw_live(last or { x = x, y = y }, { x = x, y = y })
    self.pen.last = { x = x, y = y }
    return true
end

local function segment(bb, x1, y1, x2, y2, w)
    local n = math.max(1, math.ceil(math.max(math.abs(x2 - x1), math.abs(y2 - y1))))
    local half = math.floor(w / 2)
    for i = 0, n do
        local x, y = x1 + (x2 - x1) * i / n, y1 + (y2 - y1) * i / n
        bb:paintRect(math.floor(x) - half, math.floor(y) - half, w, w, Kit.BLACK)
    end
end

-- Straight to the screen, refreshing only the bit around the newest line: fast enough to write with
function NoteView:_draw_live(from, to)
    if not (Screen.bb and Screen.refreshFast) then return end
    local w = math.max(2, Kit.dp(2))
    segment(Screen.bb, from.x, from.y, to.x, to.y, w)
    local x, y = math.floor(math.min(from.x, to.x)) - w, math.floor(math.min(from.y, to.y)) - w
    Screen:refreshFast(x, y, math.floor(math.abs(to.x - from.x)) + 2 * w + 1, math.floor(math.abs(to.y - from.y)) + 2 * w + 1)
end

function NoteView:_end_stroke(pen)
    if not pen.erase and #pen.points > 0 then
        self.entry.strokes[#self.entry.strokes + 1] = pen.points
        self.changed = true
    end
    if self.changed and self.just_saved then self.just_saved = false; self:refresh() end
    -- written shortly after the pen rests, and again on leaving
    if self.changed and UIManager.scheduleIn and not self._save_due then
        self._save_due = true
        UIManager:scheduleIn(2, function()
            self._save_due = false
            if not self.closed then self:save() end
        end)
    end
end

function NoteView:save()
    if not self.changed or Notebook.is_empty(self.entry) and not self.entry.id then return true end
    local id, err = self.notebook:save(self.entry)
    if not id then
        self.message = "Could not save the note: " .. tostring(err)
        self:refresh()
        return false
    end
    self.changed = false
    return true
end

-- -- drawing ------------------------------------------------------------------

local function lines(bb, text, px, max_w, max_lines)
    local all = Kit.wrap(bb, text, px, max_w)
    local out = {}
    for i = 1, math.min(#all, max_lines) do out[i] = all[i] end
    if #all > max_lines and max_lines > 0 then out[#out] = out[#out] .. " ..." end
    return out
end

function NoteView:paintTo(bb, x, y)
    local e, sw, sh = self.entry, self.sw, self.sh
    local pad, head, row = Kit.dp(10), Kit.dp(48), Kit.dp(44)
    local px = Kit.dp(18)
    self.rects = {}
    local function hit(id, rx, ry, rw, rh) self.rects[#self.rects + 1] = { id = id, x = rx, y = ry, w = rw, h = rh } end
    Kit.fill(bb, x, y, sw, sh, Kit.WHITE)

    if require("goreader.app.device_profile").large() then
        -- the Elipsa: GOReader's own top bar, Back and Home, the board menu in the corner with the X beside it, Open book as an icon
        local Topbar = require("goreader.ui.topbar")
        head = Topbar.height()
        local strip = Topbar.paint(bb, x, y, sw, { title = "Go Note", back = true, home = true, goto_menu = true, close = true,
            icons = e.book.path and { { id = "book", glyph = "openbook" } } or nil })
        for _, r in ipairs(strip) do self.rects[#self.rects + 1] = r end
    else
        Kit.text_left(bb, x + pad, y + head / 2, "\226\128\185 Back", Kit.dp(20), Kit.BLACK, true)
        hit("back", x, y, Kit.dp(90), head)
        Kit.text_centered(bb, x + sw / 2, y + head / 2, "Go Note", Kit.dp(20), Kit.BLACK, true)
        if e.book.path then
            Kit.text_right(bb, x + sw - pad, y + head / 2, "Open book", Kit.dp(20), Kit.BLACK, true)
            hit("book", x + sw - Kit.dp(120), y, Kit.dp(120), head)
        end
        Kit.fill(bb, x, y + head - 2, sw, 2, Kit.BLACK)
    end

    local cy = y + head + pad
    local function para(text, size, color, max_lines, bold)
        for _, l in ipairs(lines(bb, text, size, sw - 2 * pad, max_lines)) do
            Kit.text_left(bb, x + pad, cy + size * 0.65, l, size, color, bold)
            cy = cy + math.floor(size * 1.35)
        end
    end
    local where = { e.book.title or "(no book)" }
    if (e.chapter or "") ~= "" then where[#where + 1] = e.chapter end
    where[#where + 1] = (e.created or ""):sub(1, 10)
    para(table.concat(where, "  \194\183  "), Kit.dp(14), Kit.GRAY, 2)
    if #(e.topics or {}) > 0 then para(table.concat(e.topics, ", "), Kit.dp(14), Kit.DARK, 1, true) end
    if (e.quote or "") ~= "" then
        local c = e.context
        if self.expanded and c then
            if (c.before or "") ~= "" then para(c.before, Kit.dp(15), Kit.GRAY, 12) end
            para((c.here or "") ~= "" and c.here or e.quote, px, Kit.BLACK, 10)
            if (c.after or "") ~= "" then para(c.after, Kit.dp(15), Kit.GRAY, 6) end
        else
            para("\226\128\156" .. e.quote .. "\226\128\157", px, Kit.BLACK, 5)
        end
        if c then
            Kit.text_left(bb, x + pad, cy + Kit.dp(12), self.expanded and "Less" or "Expand", Kit.dp(16), Kit.BLACK, true)
            hit("expand", x, cy, Kit.dp(110), Kit.dp(28))
            cy = cy + Kit.dp(30)
        end
    end
    if (e.text or "") ~= "" then para(e.text, px, Kit.BLACK, 6, true) end
    if self.message then para(self.message, Kit.dp(15), Kit.BLACK, 2, true) end

    local buttons_y = y + sh - row - pad
    if self.diagram and not self.expanded then
        local spec = self.diagram.spec
        local side = math.min(sw - 2 * pad, math.floor(sh * 0.40), math.max(Kit.dp(120), buttons_y - cy - Kit.dp(200)))
        local scale = math.min(side / spec.width, side / spec.height)
        local DiagramView = require("goreader.ui.diagramview")
        local painter = setmetatable({ diagram = self.diagram, lay = { scale = scale } }, { __index = DiagramView })
        local dx = x + math.floor((sw - spec.width * scale) / 2)
        painter:_paint_diagram(bb, dx, cy)
        cy = cy + math.floor(spec.height * scale) + Kit.dp(4)
        if self.diagram:max() > 0 then
            Kit.button(bb, x + sw / 2 - Kit.dp(150), cy, Kit.dp(90), Kit.dp(34), "<")
            hit("d_prev", x + sw / 2 - Kit.dp(150), cy, Kit.dp(90), Kit.dp(34))
            Kit.text_centered(bb, x + sw / 2, cy + Kit.dp(17), self.diagram.frame .. " / " .. self.diagram:max(), Kit.dp(16), Kit.DARK)
            Kit.button(bb, x + sw / 2 + Kit.dp(60), cy, Kit.dp(90), Kit.dp(34), ">")
            hit("d_next", x + sw / 2 + Kit.dp(60), cy, Kit.dp(90), Kit.dp(34))
            cy = cy + Kit.dp(40)
        end
    end

    -- the writing area takes the rest
    local top = cy + pad
    self.ink = { x = x + pad, y = top, w = sw - 2 * pad, h = math.max(Kit.dp(80), buttons_y - pad - top) }
    local a = self.ink
    Kit.border(bb, a.x, a.y, a.w, a.h, 2, Kit.GRAY)
    if #e.strokes == 0 then
        Kit.text_centered(bb, a.x + a.w / 2, a.y + Kit.dp(24), "Write here with the pen", Kit.dp(15), Kit.GRAY)
    end
    local w = math.max(2, Kit.dp(2))
    for _, s in ipairs(e.strokes) do
        for i = 1, #s do
            local p, q = s[i], s[i + 1] or s[i]
            segment(bb, a.x + p[1] * a.w, a.y + p[2] * a.h, a.x + q[1] * a.w, a.y + q[2] * a.h, w)
        end
    end

    local items = {
        { "save", self.just_saved and "Saved \226\156\147" or "Save", self.just_saved and "toggle_on" or "primary" },
        { "text", "Type", "normal" }, { "topics", "Topics", "normal" },
        { "undo", "Undo", #e.strokes > 0 and "normal" or "disabled" },
        { "erase", "Erase", self.erasing and "toggle_on" or "normal" },
        { "delete", self.fresh and "Dismiss" or "Delete", "normal" },
    }
    for _, r in ipairs(Kit.button_row(bb, x + pad, buttons_y, sw - 2 * pad, row, items, Kit.dp(6))) do
        self.rects[#self.rects + 1] = r
    end
end

function NoteView:refresh() UIManager:setDirty(self, "ui") end

-- -- actions ------------------------------------------------------------------

function NoteView:do_action(id)
    local e = self.entry
    self.message = nil
    if id ~= "save" and id ~= "expand" and id ~= "d_prev" and id ~= "d_next" then self.just_saved = false end
    if id == "back" or id == "close" then return self:close()
    elseif id == "home" then
        local Topbar = require("goreader.ui.topbar")
        Topbar.leave(self, function() if Topbar.hooks.home then Topbar.hooks.home() end end)
        return true
    elseif id == "goto" then
        local Topbar = require("goreader.ui.topbar")
        Topbar.goto_menu(function(fn) Topbar.leave(self, fn) end)
        return true
    elseif id == "save" then
        if Notebook.is_empty(e) and not e.id then self.message = "Nothing to save yet."
        else
            self.changed = true                       -- write it again even if it was kept a moment ago
            if self:save() then
                self.just_saved = true
                self.fresh = false                    -- kept on purpose: removing it now asks first
            end
        end
    elseif id == "book" then
        self:close()
        if self.on_open_book then self.on_open_book(e) end
    elseif id == "expand" then self.expanded = not self.expanded
    elseif id == "d_prev" then self.diagram:prev()
    elseif id == "d_next" then self.diagram:next()
    elseif id == "text" and self.edit_text then
        self.edit_text(e.text or "", function(text)
            if text ~= nil then e.text = text; self.changed = true; self:save() end
            self:refresh()
        end)
    elseif id == "topics" and self.edit_topics then
        self.edit_topics(e, function() self.changed = true; self:save(); self:refresh() end)
    elseif id == "undo" then
        if table.remove(e.strokes) then self.changed = true; self:save() end
    elseif id == "erase" then self.erasing = not self.erasing
    elseif id == "delete" then
        local function remove()
            if e.id then self.notebook:delete(e.id) end
            self.changed = false
            self.deleted = true
            self:close()
        end
        if self.fresh then remove() elseif self.confirm_delete then self.confirm_delete(remove) end
        return true
    end
    self:refresh()
    return true
end

function NoteView:onTap(_, ges)
    local p = ges.pos
    for _, r in ipairs(self.rects) do
        if inside(r, p.x, p.y) and r.enabled ~= false then self:do_action(r.id); return true end
    end
    return true
end

function NoteView:onClose() return self:close() end

function NoteView:close()
    if self.closed then return true end
    if not self.deleted then
        -- a note made by accident and left empty leaves nothing behind
        if Notebook.is_empty(self.entry) and self.entry.id then self.notebook:delete(self.entry.id)
        elseif not self:save() then return true end
    end
    self.closed = true
    self:_detach_pen()
    UIManager:close(self)
    UIManager:setDirty("all", "full")
    if self.on_close then self.on_close() end
    return true
end

function NoteView:onCloseWidget() self:_detach_pen() end

return NoteView

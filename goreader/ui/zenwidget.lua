--[[
    goreader/ui/zenwidget.lua - GOReader on the Home page of ZenOS (zenos.koplugin), as one of its widgets.

    A title ("GOReader", which opens GOReader's home screen) over a row of the same pictures as that screen's tiles
    (Play, OGS, Saved games, Go books ...); a tap opens that one, and leaving it comes back to ZenOS. ZenOS calls
    Widget.build(plugin, ctx) with ctx.width and ctx.height (see goreader/app/zen.lua).
--]]
local InputContainer = require("ui/widget/container/inputcontainer")
local GestureRange   = require("ui/gesturerange")
local Geom           = require("ui/geometry")
local Screen         = require("device").screen
local Kit            = require("goreader.ui.kit")
local Icons          = require("goreader.ui.icons")

local Widget = InputContainer:extend{ name = "goreader_zen_widget", width = 0, height = 0, title = "GOReader",
                                      items = nil, on_title = nil }

function Widget:init()
    self.items = self.items or {}
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    local all = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.ges_events = { TapGOReaderWidget = { GestureRange:new{ ges = "tap", range = all } } }
    self._rects = {}
end

function Widget:getSize() return Geom:new{ w = self.width, h = self.height } end

function Widget:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    self._rects = {}
    local title_px = math.min(Kit.mm(4.2), math.max(14, math.floor(self.height * 0.17)))
    local title_h = math.floor(title_px * 1.5)
    local pad = math.floor(self.width * 0.015)
    Kit.text_left(bb, x + pad, y + title_h / 2, self.title .. "  \226\128\186", title_px, Kit.BLACK, true)
    Kit.fill(bb, x + pad, y + title_h - 2, self.width - 2 * pad, 2, Kit.BLACK)
    self._rects[#self._rects + 1] = { title = true, x = x, y = y, w = self.width, h = title_h }

    local n = #self.items
    if n == 0 then return end
    local cw = math.floor((self.width - 2 * pad) / n)
    local room = self.height - title_h
    local label_px = math.min(Kit.mm(3.4), math.max(11, math.floor(room * 0.17)))
    local icon = math.max(8, math.floor(math.min(cw * 0.72, room - label_px * 1.9)))
    local top = y + title_h + math.max(0, math.floor((room - icon - label_px * 1.5) / 2))
    for i, it in ipairs(self.items) do
        local cx = x + pad + (i - 1) * cw
        Icons.draw(bb, it.icon, cx + math.floor((cw - icon) / 2), top, icon, Kit.WHITE)
        Kit.text_centered(bb, cx + cw / 2, top + icon + label_px * 0.85, Kit.fit(bb, it.label, label_px, cw - 4, true), label_px, Kit.BLACK, true)
        self._rects[#self._rects + 1] = { item = it, x = cx, y = y + title_h, w = cw, h = room }
    end
end

-- Only a tap inside the widget is taken: others go on to whatever else is on the page
function Widget:onTapGOReaderWidget(_, ges)
    local p = ges and ges.pos
    if not p then return false end
    for _, r in ipairs(self._rects) do
        if p.x >= r.x and p.x < r.x + r.w and p.y >= r.y and p.y < r.y + r.h then
            if r.title then
                if self.on_title then Kit.safe(self.on_title) end
            elseif r.item.run then Kit.safe(r.item.run) end
            return true
        end
    end
    return false
end

return Widget

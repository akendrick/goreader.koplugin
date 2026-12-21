--[[
    goreader/ui/progressbox.lua - a working message with a progress bar, in the middle of the screen (Elipsa and Forma alike).

        local box = ProgressBox:new{ text = "Preparing the book…\nThis happens once." }
        UIManager:show(box)
        box:set(0.4)                  -- 40 per cent: the bar and "40%" are drawn again

    The bar is drawn, not made of text characters (whose widths do not match): a frame, and a fill inside it that starts and ends on the
    frame's own edges, so both ends line up at any percentage.
--]]

local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager      = require("ui/uimanager")
local Geom           = require("ui/geometry")
local Screen         = require("device").screen
local Kit            = require("goreader.ui.kit")

local ProgressBox = InputContainer:extend{ name = "goreader_progressbox", text = "", fraction = 0 }

-- Where everything goes (pure): the box in the middle of the screen, the bar inside it near the bottom. mm converts millimetres to pixels.
function ProgressBox.layout(sw, sh, mm, lines)
    local w = math.min(mm(100), sw - mm(8))
    local text_h = mm(6.2) * math.max(1, lines)
    local h = mm(5) + text_h + mm(4) + mm(6) + mm(3) + mm(7) + mm(4)
    local x, y = math.floor((sw - w) / 2), math.floor((sh - h) / 2)
    local bar = { x = x + mm(6), y = y + mm(5) + text_h + mm(4), w = w - 2 * mm(6), h = mm(6) }
    return { box = { x = x, y = y, w = w, h = h }, bar = bar, text_y = y + mm(5), pct_y = bar.y + bar.h + mm(3) + mm(3.5) }
end

-- The filled part of the bar, in pixels (pure): inside a 2 px frame; 0 and 1 are exactly empty and exactly full
function ProgressBox.fill_width(bar_w, fraction)
    local inner = bar_w - 4
    local f = math.max(0, math.min(1, fraction or 0))
    return math.floor(inner * f + 0.5)
end

function ProgressBox:init()
    self.sw, self.sh = Screen:getWidth(), Screen:getHeight()
    self.lines = {}
    for line in (self.text .. "\n"):gmatch("(.-)\n") do self.lines[#self.lines + 1] = line end
    self.lay = ProgressBox.layout(self.sw, self.sh, Kit.mm, #self.lines)
    self.dimen = Geom:new{ x = 0, y = 0, w = self.sw, h = self.sh }
end

function ProgressBox:getSize() return self.dimen end

function ProgressBox:onShow()
    UIManager:setDirty(self, function() return "ui", Geom:new{ x = self.lay.box.x, y = self.lay.box.y, w = self.lay.box.w, h = self.lay.box.h } end)
    return true
end

function ProgressBox:paintTo(bb, x, y)
    local L = self.lay
    Kit.fill(bb, x + L.box.x, y + L.box.y, L.box.w, L.box.h, Kit.WHITE)
    Kit.border(bb, x + L.box.x, y + L.box.y, L.box.w, L.box.h, 3, Kit.BLACK)
    local px = Kit.mm(4.2)
    for i, line in ipairs(self.lines) do
        if line ~= "" then Kit.text_centered(bb, x + L.box.x + L.box.w / 2, L.text_y + y + (i - 0.5) * Kit.mm(6.2), line, px, Kit.BLACK) end
    end
    local b = L.bar
    Kit.border(bb, x + b.x, y + b.y, b.w, b.h, 2, Kit.BLACK)
    local fw = ProgressBox.fill_width(b.w, self.fraction)
    if fw > 0 then Kit.fill(bb, x + b.x + 2, y + b.y + 2, fw, b.h - 4, Kit.BLACK) end
    Kit.text_centered(bb, x + L.box.x + L.box.w / 2, y + L.pct_y, math.floor((self.fraction or 0) * 100 + 0.5) .. "%", Kit.mm(4), Kit.DARK)
end

-- Draw the bar at this fraction (0 to 1) now: a blocking job has no other chance to paint
function ProgressBox:set(fraction)
    self.fraction = math.max(0, math.min(1, fraction or 0))
    UIManager:setDirty(self, function() return "ui", Geom:new{ x = self.lay.box.x, y = self.lay.box.y, w = self.lay.box.w, h = self.lay.box.h } end)
    UIManager:forceRePaint()
end

return ProgressBox

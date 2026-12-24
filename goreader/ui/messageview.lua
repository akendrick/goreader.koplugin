--[[
    goreader/ui/messageview.lua - one Dragon Go Server message, full screen: who and what, the words, the game offered, and the board
    diagrams drawn where they stand in the text. Long messages turn pages. The buttons at the bottom act; Back closes.

        UIManager:show(MessageView:new{
            heading = "Invitation from zed", subject = "A game?", date = "2026-12-20",
            parts = { { text = "..." }, { diagram = ... } },
            actions = { { "accept", "Accept the game" }, { "decline", "Decline" } },
            on_action = function(id) end,          -- the page closes first
            on_close = function() end,             -- Back (or Home): the page is left without doing anything
        })
--]]
local InputContainer = require("ui/widget/container/inputcontainer")
local GestureRange   = require("ui/gesturerange")
local UIManager      = require("ui/uimanager")
local Geom           = require("ui/geometry")
local Screen         = require("device").screen
local Kit            = require("goreader.ui.kit")
local Topbar         = require("goreader.ui.topbar")
local Painter        = require("goreader.ui.dgs_diagram")

local View = InputContainer:extend{ name = "goreader_messageview", covers_fullscreen = true,
    heading = "", subject = "", date = "", parts = nil, actions = nil, on_action = nil, on_close = nil, page = 1 }

function View:init()
    self.sw, self.sh = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.sw, h = self.sh }
    self.ges_events = { Tap = { GestureRange:new{ ges = "tap", range = self.dimen } },
                        Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } } }
    self.key_events = {                                          -- the Forma's page buttons; a reader without them is unaffected
        Close = { { "Back" } },
        Next = { { { "RPgFwd", "LPgFwd" } }, event = "NavKey", args = "next" },
        Prev = { { { "RPgBack", "LPgBack" } }, event = "NavKey", args = "prev" },
    }
    self.parts, self.actions = self.parts or {}, self.actions or {}
    self.rects, self.pages = {}, nil
end

function View:getSize() return self.dimen end
function View:onShow() UIManager:setDirty(self, "full"); return true end

-- The message as a column of blocks (lines of words and diagrams), cut into pages (needs a canvas to measure the words)
function View:_paginate(bb)
    local mm = Kit.mm
    local width = self.sw - 2 * mm(4)
    local top, bottom = Topbar.height(mm), mm(15)
    local room = self.sh - top - bottom - mm(4)
    local blocks = {}
    local function words(text, px, bold, gap)
        for _, line in ipairs(Kit.wrap(bb, text, px, width, bold)) do
            blocks[#blocks + 1] = { h = math.floor(px * 1.45), line = line, px = px, bold = bold }
        end
        if gap then blocks[#blocks + 1] = { h = gap } end
    end
    words(self.subject ~= "" and self.subject or "(no subject)", mm(5), true)
    if self.date ~= "" then words(self.date, mm(3.4), false) end
    blocks[#blocks + 1] = { h = mm(3) }
    for _, part in ipairs(self.parts) do
        if part.diagram then
            local d = part.diagram
            if d.title then words(d.title, mm(4.2), true) end
            local cell, w, h = Painter.size(d, width, math.floor(room * 0.8), mm)
            blocks[#blocks + 1] = { h = h + mm(3), diagram = d, cell = cell, w = w }
            for _, note in ipairs(d.notes) do words(note, mm(3.4), false) end
        elseif part.text and part.text:match("%S") then
            words(part.text, mm(4.4), false, mm(2))
        end
    end
    local pages, page, used = {}, {}, 0
    for _, b in ipairs(blocks) do
        if used + b.h > room and #page > 0 then pages[#pages + 1] = page; page, used = {}, 0 end
        if not (used == 0 and not b.line and not b.diagram) then page[#page + 1] = b; used = used + b.h end
    end
    if #page > 0 then pages[#pages + 1] = page end
    if #pages == 0 then pages[1] = {} end
    self.pages = pages
    self.page = math.max(1, math.min(self.page, #pages))
end

function View:paintTo(bb, x, y)
    local mm, sw, sh = Kit.mm, self.sw, self.sh
    self.rects = {}
    Kit.fill(bb, x, y, sw, sh, Kit.WHITE)
    for _, r in ipairs(Topbar.paint(bb, x, y, sw, { title = self.heading, back = true, home = true,
            goto_menu = self.section ~= nil, icons = Topbar.section_icons(self) })) do
        self.rects[#self.rects + 1] = r
    end
    if not self.pages then self:_paginate(bb) end
    local cy = y + Topbar.height(mm) + mm(2)
    for _, b in ipairs(self.pages[self.page]) do
        if b.line then Kit.text_left(bb, x + mm(4), cy + b.h / 2, b.line, b.px, Kit.BLACK, b.bold)
        elseif b.diagram then Painter.paint(bb, x + math.floor((sw - b.w) / 2), cy + mm(1), b.diagram, b.cell) end
        cy = cy + b.h
    end
    -- the bottom row: the pages when there is more than one, then what can be done with the message
    local bar_h = mm(15)
    local by = y + sh - bar_h
    Kit.fill(bb, x, by, sw, 2, Kit.BLACK)
    local buttons = {}
    if #self.pages > 1 then
        buttons[#buttons + 1] = { id = "page_prev", label = "\226\128\185", enabled = self.page > 1, narrow = true }
        buttons[#buttons + 1] = { id = "page_no", label = self.page .. "/" .. #self.pages, enabled = false, narrow = true }
        buttons[#buttons + 1] = { id = "page_next", label = "\226\128\186", enabled = self.page < #self.pages, narrow = true }
    end
    for _, a in ipairs(self.actions) do buttons[#buttons + 1] = { id = a[1], label = a[2], enabled = true } end
    local gap, narrow = mm(2), mm(13)
    local fixed, wide = 0, 0
    for _, b in ipairs(buttons) do if b.narrow then fixed = fixed + narrow else wide = wide + 1 end end
    local each = wide > 0 and math.floor((sw - gap * (#buttons + 1) - fixed) / wide) or 0
    local bx = x + gap
    for _, b in ipairs(buttons) do
        local w = b.narrow and narrow or each
        if b.id ~= "page_no" then Kit.border(bb, bx, by + mm(2), w, bar_h - mm(4), 2, b.enabled and Kit.BLACK or Kit.MID) end
        Kit.text_centered(bb, bx + w / 2, by + bar_h / 2, Kit.fit(bb, b.label, mm(4.3), w - mm(1), true), mm(4.3), (b.enabled or b.id == "page_no") and Kit.BLACK or Kit.MID, true)
        self.rects[#self.rects + 1] = { id = b.id, x = bx, y = by, w = w, h = bar_h, enabled = b.enabled }
        bx = bx + w + gap
    end
end

function View:turn(n)
    if not self.pages then return end
    local p = math.max(1, math.min(#self.pages, self.page + n))
    if p ~= self.page then self.page = p; UIManager:setDirty(self, "ui") end
end

function View:onNavKey(dir) self:turn(dir == "next" and 1 or -1); return true end

function View:close(then_fn)
    if self.closed then return end
    self.closed = true
    UIManager:close(self)
    UIManager:setDirty("all", "full")
    if then_fn then then_fn() elseif self.on_close then self.on_close() end
end

function View:onClose() self:close(); return true end

function View:onSwipe(_, ges)
    if ges.direction == "west" then self:turn(1) elseif ges.direction == "east" then self:turn(-1) end
    return true
end

function View:onTap(_, ges)
    local p = ges.pos
    for _, r in ipairs(self.rects) do
        if Kit.inside(r, p.x, p.y) then
            if r.enabled == false then return true end
            if r.id == "back" then self:close()
            elseif r.id == "home" then
                self:close(function() local home = self.home_action or Topbar.hooks.home; if home then home() end end)
            elseif r.id == "goto" then Topbar.goto_menu(function(fn) Topbar.leave(self, fn) end, self.section)
            elseif r.id == "wifi" then Topbar.tap_wifi(self)
            elseif r.id == "page_prev" then self:turn(-1)
            elseif r.id == "page_next" then self:turn(1)
            else self:close(function() if self.on_action then self.on_action(r.id) end end) end
            return true
        end
    end
    return true
end

Topbar.network_handlers(View)

return View

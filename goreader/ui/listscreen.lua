--[[
    goreader/ui/listscreen.lua - a page of text rows with GOReader's own top bar (the Go Notes list): Back, Home, the title, the
    board menu at the far right with the X (close) just left of it, and the paging along the bottom.

        UIManager:show(ListScreen:new{
            title = "Go Notes",
            item_table = { { text = "+ New note", mandatory = "", action = {...} },     -- a row; `bold` rows are headings (not tapped)
                           ... },
            onMenuSelect = function(screen, item) end,                                  -- a row with an `action` was tapped
            close_callback = function() end,                                            -- the page was left (Back, the X, Home)
        })

    Home and the board menu leave the page the way Back does, then go where they were asked to.
--]]
local InputContainer = require("ui/widget/container/inputcontainer")
local GestureRange   = require("ui/gesturerange")
local UIManager      = require("ui/uimanager")
local Geom           = require("ui/geometry")
local Screen         = require("device").screen
local Kit            = require("goreader.ui.kit")
local Topbar         = require("goreader.ui.topbar")

local ListScreen = InputContainer:extend{
    name = "goreader_listscreen", covers_fullscreen = true,
    title = "", item_table = nil, onMenuSelect = nil, close_callback = nil, page = 1, section = nil,
}

ListScreen.ROW_MM = 12

-- The rows that fit between the top bar and the paging row (pure)
function ListScreen.per_page(sh, mm)
    return math.max(1, math.floor((sh - 2 * Topbar.height(mm)) / mm(ListScreen.ROW_MM)))
end

function ListScreen:init()
    self.sw, self.sh = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.sw, h = self.sh }
    self.ges_events = { Tap = { GestureRange:new{ ges = "tap", range = self.dimen } } }
    self.key_events = {                                          -- the Forma's page buttons; a reader without them is unaffected
        Close = { { "Back" } },
        Next = { { { "RPgFwd", "LPgFwd" } }, event = "NavKey", args = "next" },
        Prev = { { { "RPgBack", "LPgBack" } }, event = "NavKey", args = "prev" },
    }
    self.item_table = self.item_table or {}
    self.per = ListScreen.per_page(self.sh, Kit.mm)
    self.rects = {}
end

function ListScreen:getSize() return self.dimen end

-- A page button turns the page of the list
function ListScreen:onNavKey(dir)
    local p = math.max(1, math.min(self:page_count(), self.page + (dir == "next" and 1 or -1)))
    if p ~= self.page then self.page = p; self:refresh() end
    return true
end

function ListScreen:page_count() return math.max(1, math.ceil(#self.item_table / self.per)) end

function ListScreen:onShow()
    UIManager:setDirty(self, "full")
    return true
end

function ListScreen:paintTo(bb, x, y)
    local mm, sw, sh = Kit.mm, self.sw, self.sh
    self.rects = {}
    Kit.fill(bb, x, y, sw, sh, Kit.WHITE)
    for _, r in ipairs(Topbar.paint(bb, x, y, sw, { title = self.title, back = true, home = true, goto_menu = true, close = true,
            icons = Topbar.section_icons(self) })) do
        self.rects[#self.rects + 1] = r
    end
    local top = Topbar.height(mm)
    local row_h, px = mm(ListScreen.ROW_MM), mm(4.4)
    local first = (self.page - 1) * self.per
    self.row_rects = {}
    for i = 1, self.per do
        local item = self.item_table[first + i]
        if not item then break end
        local ry = y + top + (i - 1) * row_h
        if item.bold then Kit.fill(bb, x, ry, sw, row_h, Kit.PALE) end
        Kit.fill(bb, x, ry + row_h - 1, sw, 1, Kit.MID)
        local right = (item.mandatory or "") ~= "" and item.mandatory or nil
        local room = sw - 2 * mm(3) - (right and (Kit.text_width(bb, right, math.floor(px * 0.8), false) + mm(3)) or 0)
        Kit.text_left(bb, x + mm(3), ry + row_h / 2, Kit.fit(bb, item.text, px, room, item.bold), px, Kit.BLACK, item.bold and true or false)
        if right then Kit.text_right(bb, x + sw - mm(3), ry + row_h / 2, right, math.floor(px * 0.8), Kit.DARK, false) end
        if item.action then self.row_rects[#self.row_rects + 1] = { item = item, x = 0, y = top + (i - 1) * row_h, w = sw, h = row_h } end
    end
    local more = self:page_count() > 1
    local by = y + sh - top
    for _, r in ipairs(Topbar.paint_bottom(bb, x, by, sw, { icons = {
        { id = "prev", glyph = "chevron_left", enabled = more and self.page > 1 },
        { id = "page", label = self.page .. "/" .. self:page_count() },
        { id = "next", glyph = "chevron_right", enabled = more and self.page < self:page_count() },
    } })) do self.rects[#self.rects + 1] = r end
end

function ListScreen:refresh() UIManager:setDirty(self, "ui") end

-- Close the page (what Back, the X and a tap on Home start with); the caller's close_callback runs once
function ListScreen:close()
    if self.closed then return end
    self.closed = true
    UIManager:close(self)
    UIManager:setDirty("all", "full")
    if self.close_callback then self.close_callback() end
end

function ListScreen:onClose() self:close(); return true end

function ListScreen:onTap(_, ges)
    local p = ges.pos
    for _, r in ipairs(self.rects) do
        if Kit.inside(r, p.x, p.y) and r.enabled ~= false then
            local id = r.id
            if id == "back" or id == "close" then self:close()
            elseif id == "home" then Topbar.leave(self, function() local home = self.home_action or Topbar.hooks.home; if home then home() end end)
            elseif id == "goto" then Topbar.goto_menu(function(fn) Topbar.leave(self, fn) end, self.section)
            elseif id == "wifi" then Topbar.tap_wifi(self)
            elseif id == "prev" and self.page > 1 then self.page = self.page - 1; self:refresh()
            elseif id == "next" and self.page < self:page_count() then self.page = self.page + 1; self:refresh() end
            return true
        end
    end
    for _, r in ipairs(self.row_rects or {}) do
        if Kit.inside(r, p.x, p.y) then
            if self.onMenuSelect then self.onMenuSelect(self, r.item) end
            return true
        end
    end
    return true
end

Topbar.network_handlers(ListScreen)

return ListScreen

--[[
    goreader/ui/menutiles.lua - what the menu icon at the top right of a page opens on the Elipsa: the tiles of GOReader's home
    screen, smaller, in a panel under the icon. The page stays where it is underneath.

        UIManager:show(MenuTiles:new{
            items = { { label = "DGS", icon = "board2d", run = fn() },                -- leaves the page, then runs
                      { label = "Play", icon = "play", children = { ... } },           -- shows these in the same panel
                      { label = "Receive games", icon = "localsend", run = fn(), stay = true } },   -- runs without leaving the page
            leave = function(fn) end,          -- closes the page that is showing, then runs fn
        })
--]]
local InputContainer = require("ui/widget/container/inputcontainer")
local GestureRange   = require("ui/gesturerange")
local UIManager      = require("ui/uimanager")
local Geom           = require("ui/geometry")
local Screen         = require("device").screen
local Kit            = require("goreader.ui.kit")
local Icons          = require("goreader.ui.icons")
local Topbar         = require("goreader.ui.topbar")

local MenuTiles = InputContainer:extend{ name = "goreader_menutiles", items = {}, leave = nil }

MenuTiles.COLS = 3
MenuTiles.TILE_MM = 30

-- The rectangles of the panel and its tiles (pure): under the top strip, against the right edge
function MenuTiles.layout(sw, mm, n, top)
    local pad, gap, tile = mm(2), mm(1.6), mm(MenuTiles.TILE_MM)
    local cols = MenuTiles.COLS
    local rows = math.max(1, math.ceil(n / cols))
    local w = 2 * pad + cols * tile + (cols - 1) * gap
    local h = 2 * pad + rows * tile + (rows - 1) * gap
    local x, y = sw - w - mm(1), top
    local cells = {}
    for i = 1, n do
        local c, r = (i - 1) % cols, math.floor((i - 1) / cols)
        cells[i] = { x = x + pad + c * (tile + gap), y = y + pad + r * (tile + gap), w = tile, h = tile }
    end
    return { panel = { x = x, y = y, w = w, h = h }, cells = cells }
end

function MenuTiles:init()
    self.sw, self.sh = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.sw, h = self.sh }
    self.ges_events = { Tap = { GestureRange:new{ ges = "tap", range = self.dimen } } }
    self.key_events = { Close = { { "Back" } } }
    self:_show_level(nil)
end

function MenuTiles:getSize() return self.dimen end

-- nil: the top level; a list: the tiles under one of them, after a Back tile (which goes up one level at a time)
function MenuTiles:_show_level(children)
    self.levels = self.levels or {}
    if children then self.levels[#self.levels + 1] = children end
    local under = self.levels[#self.levels]
    local tiles = {}
    if under then
        tiles[1] = { label = "Back", glyph = "back", back = true }
        for _, it in ipairs(under) do tiles[#tiles + 1] = it end
    else
        for _, it in ipairs(self.items) do tiles[#tiles + 1] = it end
    end
    self.tiles = tiles
    self.lay = MenuTiles.layout(self.sw, Kit.mm, #tiles, Topbar.height())
end

-- KOReader does not send a window to the e-ink screen unless the window asks
function MenuTiles:onShow()
    UIManager:setDirty(self, function() return "ui", self.dimen end)
    return true
end

function MenuTiles:paintTo(bb, x, y)
    local P = self.lay.panel
    Kit.fill(bb, x + P.x, y + P.y, P.w, P.h, Kit.BLACK)
    Kit.fill(bb, x + P.x + 3, y + P.y + 3, P.w - 6, P.h - 6, Kit.WHITE)
    local px = Kit.mm(3.9)
    local line_h = math.floor(px * 1.2)
    for i, tile in ipairs(self.tiles) do
        local c = self.lay.cells[i]
        Kit.fill(bb, x + c.x, y + c.y, c.w, c.h, Kit.PALE)
        Kit.border(bb, x + c.x, y + c.y, c.w, c.h, 2, Kit.BLACK)
        local icon = math.floor(c.w * 0.5)
        local ix, iy = x + c.x + math.floor((c.w - icon) / 2), y + c.y + math.floor(c.h * 0.08)
        if tile.glyph then Topbar.glyph(bb, tile.glyph, ix, iy, icon, Kit.BLACK)
        else Icons.draw(bb, tile.icon, ix, iy, icon, Kit.PALE) end
        local room = c.w - Kit.mm(1.6)
        local lines = Kit.wrap(bb, tile.label, px, room, true)
        local shown = math.min(#lines, 2)
        local top = c.y + math.floor(c.h * 0.08) + icon
        local first = top + math.floor((c.y + c.h - top - shown * line_h) / 2)
        for li = 1, shown do
            local text = lines[li]
            if li == 2 and #lines > 2 then text = Kit.fit(bb, table.concat(lines, " ", 2), px, room, true) end
            Kit.text_centered(bb, x + c.x + c.w / 2, y + first + (li - 0.5) * line_h, text, px, Kit.BLACK, true)
        end
    end
end

function MenuTiles:_dismiss()
    UIManager:close(self)
    UIManager:setDirty("all", "ui")
end

function MenuTiles:onTap(_, ges)
    local p = ges.pos
    for i, c in ipairs(self.lay.cells) do
        if Kit.inside(c, p.x, p.y) then
            local tile = self.tiles[i]
            if tile.back or tile.children then
                if tile.back then table.remove(self.levels) end
                self:_show_level(tile.children)
                UIManager:setDirty("all", "ui")               -- the panel changed size: the page under it is drawn again too
            else
                self:_dismiss()
                if tile.stay or not self.leave then Kit.safe(tile.run)
                else Kit.safe(function() self.leave(tile.run) end) end
            end
            return true
        end
    end
    if not Kit.inside(self.lay.panel, p.x, p.y) then self:_dismiss() end
    return true
end

function MenuTiles:onClose()
    self:_dismiss()
    return true
end

return MenuTiles

--[[
    goreader/ui/tagchips.lua - the boxes for the tags of saved games, drawn the same way everywhere: a box with the tag's picture
    (and its name), white with a black edge, and inverted (black, the picture on a white patch, white letters) when it is chosen.

        TagChips.icon_chip(bb, x, y, size, chip)          -- the picture only (the bar under the page of boards)
        TagChips.text_width(bb, chip, h, px)              -- how wide a box with the name is
        TagChips.text_chip(bb, x, y, w, h, chip, px)      -- the picture and the name (the press-and-hold window)

    chip = { id, label, mark (the picture: an id of Icons.tag), selected, glyph (a Topbar glyph instead of a picture) }
--]]
local Kit    = require("goreader.ui.kit")
local Icons  = require("goreader.ui.icons")
local Topbar = require("goreader.ui.topbar")

local TagChips = {}

local function picture(bb, c, x, y, size)
    if c.glyph then
        Topbar.glyph(bb, c.glyph, x, y, size, c.selected and Kit.WHITE or Kit.BLACK)
    else
        if c.selected then Kit.fill(bb, x - 3, y - 3, size + 6, size + 6, Kit.WHITE) end         -- the picture on a white patch in a black box
        Icons.tag(bb, c.mark or c.id, x, y, size)
    end
end

local function box(bb, x, y, w, h, selected)
    Kit.fill(bb, x, y, w, h, selected and Kit.BLACK or Kit.WHITE)
    Kit.border(bb, x, y, w, h, 3, Kit.BLACK)
end

function TagChips.icon_chip(bb, x, y, size, c)
    box(bb, x, y, size, size, c.selected)
    local icon = math.floor(size * 0.72)
    picture(bb, c, x + math.floor((size - icon) / 2), y + math.floor((size - icon) / 2), icon)
end

function TagChips.text_width(bb, c, h, px)
    local inner = Kit.mm(1.6)
    return inner + math.floor(h * 0.74) + inner + Kit.text_width(bb, c.label, px, true) + Kit.mm(2.8)
end

function TagChips.text_chip(bb, x, y, w, h, c, px)
    box(bb, x, y, w, h, c.selected)
    local inner, icon = Kit.mm(1.6), math.floor(h * 0.74)
    picture(bb, c, x + inner, y + math.floor((h - icon) / 2), icon)
    Kit.text_left(bb, x + inner + icon + inner, y + h / 2, c.label, px, c.selected and Kit.WHITE or Kit.BLACK, true)
end

return TagChips

--[[
    goreader/book/hotcorner.lua - the hot corner of a Go book (the Elipsa): GOReader's menu icon (the small board with two stones that is at the
    top right of its own pages), drawn the same size in one corner of the page. A tap on it
    opens GOReader's menu (the home tiles, in a panel over the page) so the reader can go to Play, OGS, Settings and back without
    closing the book. Settings: books.corner_on (on by default) and books.corner (top right by default).

        HotCorner.rect(corner, sw, sh, mm)            -> { x, y, w, h } of the picture, in screen pixels (pure)
        HotCorner.touch(corner, sw, sh, mm)           -> the same rectangle, grown to a finger-sized target (pure)
        HotCorner.paint(bb, x, y, rect, draw)         -> draws the white square and the icon
        HotCorner.install{ ui, Env, Screen, Icons, open_menu, Kit }   -> true when installed

    The picture is drawn by a KOReader view module (it is painted with the page, so it comes back with every page turn), and a tap
    on it is taken in the reader's gesture handler before anything else sees it. Both read the settings each time, so a change in
    Settings applies to the book that is open.
--]]

local HotCorner = {}

HotCorner.CORNERS = { "top_right", "top_left", "bottom_right", "bottom_left" }
HotCorner.NAMES = { top_right = "Top right", top_left = "Top left", bottom_right = "Bottom right", bottom_left = "Bottom left" }
HotCorner.SIZE_MM = 10         -- the square: the icon in it comes out the size of the one in GOReader's top strip
HotCorner.EDGE_MM = 1.5        -- its distance from the edges of the screen
HotCorner.GROW_MM = 3          -- the touch target is this much larger all round

function HotCorner.rect(corner, sw, sh, mm)
    local w = mm(HotCorner.SIZE_MM)
    local e = mm(HotCorner.EDGE_MM)
    local x = (corner == "top_left" or corner == "bottom_left") and e or (sw - w - e)
    local y = (corner == "top_left" or corner == "top_right") and e or (sh - w - e)
    return { x = x, y = y, w = w, h = w }
end

function HotCorner.touch(corner, sw, sh, mm)
    local r = HotCorner.rect(corner, sw, sh, mm)
    local g = mm(HotCorner.GROW_MM)
    local x0, y0 = math.max(0, r.x - g), math.max(0, r.y - g)
    local x1, y1 = math.min(sw, r.x + r.w + g), math.min(sh, r.y + r.h + g)
    return { x = x0, y = y0, w = x1 - x0, h = y1 - y0 }
end

local function inside(r, px, py) return px >= r.x and px < r.x + r.w and py >= r.y and py < r.y + r.h end
HotCorner.inside = inside

-- The corner in use, or nil when the reader has switched it off (or the setting cannot be read)
function HotCorner.current(settings)
    local ok, on, corner = pcall(function() return settings:get("books.corner_on"), settings:get("books.corner") end)
    if not ok or on == false then return nil end
    for _, c in ipairs(HotCorner.CORNERS) do if c == corner then return c end end
    return "top_right"
end

-- White square (so the page does not show through), the icon inside it: it has its own frame. draw(bb, x, y, size) draws it.
function HotCorner.paint(bb, x, y, rect, draw, kit)
    local px, py = x + rect.x, y + rect.y
    kit.fill(bb, px, py, rect.w, rect.h, kit.WHITE)
    local inner = rect.w - 8
    draw(bb, px + 4, py + 4, inner)
end

--[[ opts: ui (the ReaderUI), settings() -> the settings, Screen, mm(n), Kit, draw(bb, x, y, size), open_menu(), logger (optional).
     Returns true when installed, false when this KOReader has no view module to paint with or no gesture handler to take taps in. ]]
function HotCorner.install(opts)
    local ui = opts.ui
    if not (ui and ui.view and type(ui.view.registerViewModule) == "function") then return false end
    if type(ui.onGesture) ~= "function" then return false end
    if ui._goreader_hot_corner then return true end
    ui._goreader_hot_corner = true
    local function size() return opts.Screen:getWidth(), opts.Screen:getHeight() end

    ui.view:registerViewModule("goreader_hot_corner", {
        paintTo = function(_, bb, x, y)
            local corner = HotCorner.current(opts.settings())
            if not corner then return end
            local sw, sh = size()
            HotCorner.paint(bb, x, y, HotCorner.rect(corner, sw, sh, opts.mm), opts.draw, opts.Kit)
        end,
    })

    local original = ui.onGesture
    ui.onGesture = function(this, ev, ...)
        if type(ev) == "table" and ev.ges == "tap" and type(ev.pos) == "table" and ev.pos.x and ev.pos.y then
            local corner = HotCorner.current(opts.settings())
            if corner then
                local sw, sh = size()
                if inside(HotCorner.touch(corner, sw, sh, opts.mm), ev.pos.x, ev.pos.y) then
                    if opts.logger then opts.logger.info("GOReader: hot corner tapped") end
                    opts.open_menu()
                    return true
                end
            end
        end
        return original(this, ev, ...)
    end
    return true
end

return HotCorner

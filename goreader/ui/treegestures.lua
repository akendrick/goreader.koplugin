--[[
    goreader/ui/treegestures.lua - two fingers on a game tree: drag it about, pinch to zoom it. Shared by the tree under the
    board in Try moves and the full-screen variation tree of Saved games, Dragon Go Server and Play, so that they all behave
    the same way.

    KOReader reports a two-finger drag (two_finger_pan: how far the middle between the fingers has moved) and a pinch
    (inward_pan / outward_pan: the distance between them now and when they went down) many times while the fingers move, and
    once more at the end if it was quick (two_finger_swipe, pinch, spread). The first event of a gesture says where the tree
    was, and every later one is worked out from that, so that the tree follows the fingers and not the number of events.

        TreeGestures.install(View)                       -- adds the handlers below to a widget class
        self.ges_events = TreeGestures.events(Geom)      -- ... listened for inside this rectangle (add Tap and the rest to it)

    What the widget keeps up to date (every time it is painted):
        self.c0, self.r0      the first column and row shown, in whole moves       self.zoom   1 = the size it starts at
        self.tg = { base,     the size of a move at zoom 1, in pixels               cell        the size now
                    tx, ty    top left of the moves' area (right of a start bar)    bar_w       width of a bar to the left, or 0
                    first_col the column that is just right of the bar               area_w, area_h   the room for the moves
                    ncols, nrows   how many columns and rows the tree has from first_col, and from the top
                    rows, cols     how many fit now                                  max_c0, max_r0   the furthest it can be moved }
        self.tree_region      the part of the screen to redraw while moving (a Geom), or nil for all of it
    The widget draws the tree from those, and `self.manual` says it has been moved by hand (so that it does not snap back).
--]]
local GestureRange = require("ui/gesturerange")
local UIManager    = require("ui/uimanager")
local Kit          = require("goreader.ui.kit")

local TreeGestures = {}
TreeGestures.ZOOM_MIN, TreeGestures.ZOOM_MAX = 0.7, 2.6

local clamp = Kit.clamp
local function round(v) return math.floor(v + 0.5) end
local function now()
    local ok, socket = pcall(require, "socket")
    return (ok and socket and socket.gettime) and socket.gettime() or os.clock()
end

-- The size of a move at this zoom
function TreeGestures.cell_for(base, zoom) return math.max(Kit.mm(3), math.floor(base * zoom)) end

-- The gestures to listen for, inside `range` (a Geom)
function TreeGestures.events(range)
    return {
        TreePan = { GestureRange:new{ ges = "two_finger_pan", range = range } },
        TreeSwipe = { GestureRange:new{ ges = "two_finger_swipe", range = range } },
        TreeInward = { GestureRange:new{ ges = "inward_pan", range = range } },
        TreeOutward = { GestureRange:new{ ges = "outward_pan", range = range } },
        TreePinch = { GestureRange:new{ ges = "pinch", range = range } },
        TreeSpread = { GestureRange:new{ ges = "spread", range = range } },
    }
end

function TreeGestures.install(View)
    -- The state at the start of a gesture of this kind (a new one if the last event was a while ago)
    function View:_gesture(kind)
        local g, t = self.gest, now()
        if not g or g.kind ~= kind or t - g.last > 0.8 then
            g = { kind = kind, c0 = self.c0, r0 = self.r0, zoom = self.zoom, cell = self.tg and self.tg.cell or 1 }
            self.gest = g
        end
        g.last = t
        return g
    end

    -- Show the tree as it now is: at once if it has been a while, else a little after the last movement, so that the screen is
    -- not redrawn at every touch event
    function View:_tree_moved()
        self.manual = true
        local t = now()
        if self._drawn_at and t - self._drawn_at < 0.5 then
            if self._soon then UIManager:unschedule(self._soon) end
            self._soon = function() self._soon = nil; self:_draw_tree() end
            UIManager:scheduleIn(0.2, self._soon)
        else
            self:_draw_tree()
        end
    end

    function View:_draw_tree()
        if self.closed then return end
        self._drawn_at = now()
        UIManager:setDirty(self, "ui", self.tree_region)
    end

    function View:onTreePan(_, ges)
        if not self.tg or not (ges and ges.relative) then return true end
        local g = self:_gesture("pan")
        self.c0 = clamp(round(g.c0 - ges.relative.x / self.tg.cell), 0, self.tg.max_c0)
        self.r0 = clamp(round(g.r0 - ges.relative.y / self.tg.cell), 0, self.tg.max_r0)
        self:_tree_moved()
        return true
    end

    function View:onTreeSwipe(_, ges)                          -- a quick two-finger drag that came in one piece
        if not self.tg or not (ges and ges.pos and ges.end_pos) then return true end
        local g = self.gest
        if g and g.kind == "pan" and now() - g.last < 0.8 then self.gest = nil; return true end     -- already followed
        local g2 = self:_gesture("pan")
        self.c0 = clamp(round(g2.c0 - (ges.end_pos.x - ges.pos.x) / self.tg.cell), 0, self.tg.max_c0)
        self.r0 = clamp(round(g2.r0 - (ges.end_pos.y - ges.pos.y) / self.tg.cell), 0, self.tg.max_r0)
        self.gest = nil
        self:_tree_moved()
        return true
    end

    -- Pinching: the zoom follows how far apart the fingers are compared with when they went down, and the part of the tree
    -- under the fingers stays where it is
    function View:_pinched(ges)
        local tg = self.tg
        if not tg or not (ges and ges.span and ges.start_span and ges.start_span > 0) then return true end
        local g = self:_gesture("zoom")
        if not g.ax then g.ax, g.ay = ges.pos and ges.pos.x or tg.tx, ges.pos and ges.pos.y or tg.ty end
        self.zoom = clamp(g.zoom * ges.span / ges.start_span, TreeGestures.ZOOM_MIN, TreeGestures.ZOOM_MAX)
        local cell = TreeGestures.cell_for(tg.base, self.zoom)
        local first = tg.first_col
        local u = (g.ax - tg.tx) / g.cell + g.c0 + first - 0.5           -- the column and row under the fingers
        local v = (g.ay - tg.ty) / g.cell + g.r0 - 0.5
        local rows = math.max(1, math.floor(tg.area_h / cell))
        local cols = math.max(1, math.floor(tg.area_w / cell))
        self.c0 = clamp(round(u - first + 0.5 - (g.ax - tg.tx) / cell), 0, math.max(0, tg.ncols - cols))
        self.r0 = clamp(round(v + 0.5 - (g.ay - tg.ty) / cell), 0, math.max(0, tg.nrows - rows))
        self:_tree_moved()
        return true
    end
    function View:onTreeInward(_, ges) return self:_pinched(ges) end
    function View:onTreeOutward(_, ges) return self:_pinched(ges) end
    function View:onTreePinch(_, ges) local r = self:_pinched(ges); self.gest = nil; return r end
    function View:onTreeSpread(_, ges) local r = self:_pinched(ges); self.gest = nil; return r end
end

return TreeGestures

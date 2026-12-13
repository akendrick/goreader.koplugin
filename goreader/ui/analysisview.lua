--[[
    goreader/ui/analysisview.lua - the screen for an analysed game on the large reader. From the top: players, board,
    the move about to be played (what it cost, who is ahead), the graph of the whole game, buttons.

    On the graph the line is the lead in points, Black's downwards in black, White's upwards in white. A dot marks a
    major error: White's along the top, Black's along the bottom. Tap the graph to go there.

        UIManager:show(AnalysisView:new{ controller = AnalysisController, on_close = fn })
--]]

local InputContainer = require("ui/widget/container/inputcontainer")
local GestureRange   = require("ui/gesturerange")
local UIManager      = require("ui/uimanager")
local Geom           = require("ui/geometry")
local Screen         = require("device").screen
local Kit            = require("goreader.ui.kit")
local BoardView      = require("goreader.ui.boardview")
local Topbar         = require("goreader.ui.topbar")
local DeviceProfile  = require("goreader.app.device_profile")

local View = InputContainer:extend{ name = "goreader_analysisview", covers_fullscreen = true, controller = nil, on_close = nil }

function View:init()
    self.sw, self.sh = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.sw, h = self.sh }
    self.ges_events = { Tap = { GestureRange:new{ ges = "tap", range = self.dimen } } }
    self.key_events = { Close = { { "Back" } } }
    self.rects = {}
end

function View:getSize() return self.dimen end

--[[ Where each part goes (pure). dp turns design units into pixels. ]]
function View.layout(sw, sh, dp)
    local pad = dp(8)
    local head, panel = dp(36), dp(64)
    local graph = math.floor(sh * 0.17)
    local row, gap = dp(36), dp(6)
    local rows_h = row + 2 * gap
    local board = math.min(sw - 2 * pad, sh - head - panel - graph - rows_h - pad)
    local y = head
    local L = { pad = pad, head = { y = 0, h = head } }
    L.board = { x = math.floor((sw - board) / 2), y = y, size = board }; y = y + board
    L.panel = { y = y, h = panel }; y = y + panel
    L.graph = { x = pad, y = y, w = sw - 2 * pad, h = graph - dp(12) }      -- move numbers go under it
    L.rows = { y = sh - rows_h + gap, h = row, gap = gap }
    return L
end

--[[ The same screen for the Elipsa 2E: the icon strip along the top (Back, Home, title, move count, Go to), a bar with the
     players, the board, the panel, the graph, and a row of icons along the bottom. `mm` turns millimetres into pixels. ]]
function View.layout_large(sw, sh, mm, dp)
    local pad = mm(1.5)
    local strip, players = Topbar.height(mm), mm(8.5)
    local head = strip + players
    local panel = dp(64)
    local graph = math.floor(sh * 0.15)
    local row, gap = mm(11), mm(1)
    local rows_h = row + 2 * gap
    local board = math.min(sw - 2 * pad, sh - head - panel - graph - rows_h - pad)
    local y = head
    local L = { pad = pad, large = true, head = { y = 0, h = head }, strip = { y = 0, h = strip }, players = { y = strip, h = players } }
    L.board = { x = math.floor((sw - board) / 2), y = y, size = board }; y = y + board
    L.panel = { y = y, h = panel }; y = y + panel
    L.graph = { x = pad, y = y, w = sw - 2 * pad, h = graph - dp(12) }
    L.rows = { y = sh - rows_h + gap, h = row, gap = gap }
    return L
end

-- Graph column for a move, and the move under a column (pure)
function View.graph_x(g, move, total) return g.x + math.floor((g.w - 1) * move / math.max(1, total) + 0.5) end
function View.graph_move(g, x, total)
    return math.max(0, math.min(total, math.floor((x - g.x) / math.max(1, g.w - 1) * total + 0.5)))
end

-- The largest lead the graph must fit, rounded up to something even
function View.graph_range(scores)
    local top = 20
    for _, v in pairs(scores) do top = math.max(top, math.abs(v)) end
    return math.ceil(top / 10) * 10
end

local function disc(bb, x, y, r, c) bb:paintCircle(math.floor(x), math.floor(y), math.floor(r), c) end

function View:_paint_graph(bb, x, y, g, data)
    local gx, gy, gw, gh = x + g.x, y + g.y, g.w, g.h
    Kit.fill(bb, gx, gy, gw, gh, Kit.PALE)
    Kit.border(bb, gx, gy, gw, gh, 1, Kit.DARK)
    local dot = Kit.dp(5)
    local mid, half = gy + math.floor(gh / 2), math.floor(gh / 2) - 3 * dot
    local range = View.graph_range(data.scores)
    -- the lead, column by column; between analysed positions the line runs straight
    local moves = {}
    for move in pairs(data.scores) do moves[#moves + 1] = move end
    table.sort(moves)
    local k = 1
    for col = 0, gw - 1, 2 do
        local at = col / math.max(1, gw - 1) * data.total
        while moves[k + 1] and moves[k + 1] <= at do k = k + 1 end
        local a, b = moves[k], moves[k + 1]
        if a then
            local v = data.scores[a]
            if b and b > a and at > a then v = v + (data.scores[b] - v) * (at - a) / (b - a) end
            local h = math.floor(math.abs(v) / range * half + 0.5)
            if h > 0 and v >= 0 then bb:paintRect(gx + col, mid, 2, h, Kit.BLACK)   -- Black ahead: downwards
            elseif h > 0 then
                bb:paintRect(gx + col, mid - h, 2, h, Kit.WHITE)
                bb:paintRect(gx + col, mid - h, 2, math.min(3, h), Kit.BLACK)
            end
        end
    end
    bb:paintRect(gx, mid, gw, 1, Kit.DARK)
    -- guide lines at half the range
    local guide = range / 2
    for _, side in ipairs({ { "W", -1 }, { "B", 1 } }) do
        local ly = mid + side[2] * math.floor(half / 2)
        for dx = 0, gw - 1, Kit.dp(8) do bb:paintRect(gx + dx, ly, Kit.dp(4), 1, Kit.GRAY) end
        Kit.text_left(bb, gx + Kit.dp(4), ly - Kit.dp(7), side[1] .. "+" .. math.floor(guide), Kit.dp(11), Kit.DARK, true)
    end
    -- move numbers underneath: the first, every fiftieth, the last
    local marks = { 1 }
    for m = 50, data.total - 20, 50 do marks[#marks + 1] = m end
    marks[#marks + 1] = data.total
    for _, m in ipairs(marks) do
        local tx = math.max(gx + Kit.dp(8), math.min(gx + gw - Kit.dp(10), x + View.graph_x(g, m, data.total)))
        Kit.text_centered(bb, tx, gy + gh + Kit.dp(6), tostring(m), Kit.dp(11), Kit.DARK)
    end
    -- where we are
    local cx = x + View.graph_x(g, data.cursor, data.total)
    bb:paintRect(cx - 1, gy, 3, gh, Kit.DARK)
    -- the errors: a black dot is Black's, a white dot White's
    for _, e in ipairs(data.errors) do
        local ex = x + View.graph_x(g, e.move - 1, data.total)
        local ey = e.color == "B" and (gy + gh - dot - 3) or (gy + dot + 3)
        local r = e.kind == "blunder" and dot + 2 or dot
        disc(bb, ex, ey, r, e.color == "B" and Kit.WHITE or Kit.BLACK)
        disc(bb, ex, ey, r - 3, e.color == "B" and Kit.BLACK or Kit.WHITE)
    end
end

function View:paintTo(bb, x, y)
    local st = self.controller:state()
    self.st = st
    local large = DeviceProfile.current().layout == "large"
    local L = large and View.layout_large(self.sw, self.sh, Kit.mm, Kit.dp) or View.layout(self.sw, self.sh, Kit.dp)
    self.lay = L
    self.rects = {}
    local sw, pad = self.sw, L.pad
    Kit.fill(bb, x, y, sw, self.sh, Kit.WHITE)

    -- one bar: the way out, then who played (on the Elipsa: the icon strip, then a bar of players)
    local py = y + L.head.h / 2
    local from = Kit.dp(78)
    if L.large then
        local counter = st.graph.cursor .. " / " .. st.graph.total
        for _, r in ipairs(Topbar.paint(bb, x, y, sw, { title = "Analysed game", back = true, home = true, goto_menu = true, icons = { { label = counter } } })) do
            self.rects[#self.rects + 1] = r
        end
        py = y + L.strip.h + L.players.h / 2
        from = pad
    else
        Kit.text_left(bb, x + pad, py, "\226\128\185 Back", Kit.dp(17), Kit.BLACK, true)
    end
    local each = math.floor((sw - from - pad) / 2)
    for i, p in ipairs({ { st.black, "B", st.captures.B }, { st.white, "W", st.captures.W } }) do
        local px = x + from + (i - 1) * each
        disc(bb, px + Kit.dp(8), py, Kit.dp(8), Kit.BLACK)
        if p[2] == "W" then disc(bb, px + Kit.dp(8), py, Kit.dp(8) - 3, Kit.WHITE) end
        local text = p[1].name .. (p[1].rank ~= "" and (" " .. p[1].rank) or "") .. "  \194\183  " .. p[3]
        Kit.text_left(bb, px + Kit.dp(22), py, text, Kit.dp(14), Kit.BLACK, false, each - Kit.dp(30))
    end
    if not L.large then Kit.fill(bb, x, y + L.head.h - 2, sw, 2, Kit.BLACK)
    else Kit.fill(bb, x, y + L.head.h - 1, sw, 1, Kit.LIGHT) end

    local B = L.board
    local blay = BoardView.layout(B.size, st.board.size, {})
    self.board_lay = blay
    BoardView.paint(bb, x + B.x, y + B.y, blay, st.board, {})
    -- the move about to be played: its number where it will go; dark with a heavy ring when it is an error
    local a = st.ahead
    if a and a.col then
        local mx, my = BoardView.px(blay, a.col, a.row)
        mx, my = x + B.x + mx, y + B.y + my
        local r = blay.r
        disc(bb, mx, my, r + (a.error and 5 or 0), a.error and Kit.BLACK or Kit.DARK)
        disc(bb, mx, my, r - 3, a.error and Kit.DARK or Kit.WHITE)
        Kit.text_centered(bb, mx, my, tostring(a.number), math.floor(r * (a.number > 99 and 0.8 or 1.0)),
            a.error and Kit.WHITE or Kit.BLACK, true)
    end

    -- the panel: move number, what kind of move, points lost, and who is ahead
    local top = y + L.panel.y
    local line = top + Kit.dp(20)
    if a then
        disc(bb, x + pad + Kit.dp(16), line, Kit.dp(16), Kit.BLACK)
        if a.color == "W" then disc(bb, x + pad + Kit.dp(16), line, Kit.dp(16) - 3, Kit.WHITE) end
        Kit.text_centered(bb, x + pad + Kit.dp(16), line, tostring(a.number), Kit.dp(13), a.color == "W" and Kit.BLACK or Kit.WHITE, true)
        local name = a.error == "blunder" and "Blunder" or a.error == "mistake" and "Mistake" or "Next move"
        if a.pass then name = name .. " (pass)" end
        local bx, bw, bh = x + pad + Kit.dp(42), Kit.dp(100), Kit.dp(28)
        if a.error then
            Kit.fill(bb, bx, line - bh / 2, bw, bh, Kit.BLACK)
            Kit.text_centered(bb, bx + bw / 2, line, name, Kit.dp(15), Kit.WHITE, true)
        else
            Kit.text_left(bb, bx, line, name, Kit.dp(15), Kit.BLACK)
        end
        if a.loss then Kit.text_left(bb, bx + bw + Kit.dp(14), line, "-" .. math.floor(a.loss + 0.5) .. " points", Kit.dp(17), Kit.BLACK, true) end
    end
    if st.score_text then
        local bw, bh = Kit.dp(120), Kit.dp(28)
        local bx = x + sw - pad - bw
        Kit.fill(bb, bx, line - bh / 2, bw, bh, Kit.BLACK)
        if st.score < 0 then Kit.fill(bb, bx + 3, line - bh / 2 + 3, bw - 6, bh - 6, Kit.WHITE) end
        Kit.text_centered(bb, bx + bw / 2, line, st.score_text, Kit.dp(17), st.score < 0 and Kit.BLACK or Kit.WHITE, true)
    end
    if st.text ~= "" then
        Kit.text_left(bb, x + pad, top + Kit.dp(50), st.text, Kit.dp(14), Kit.BLACK, false, sw - 2 * pad)
    end

    self:_paint_graph(bb, x, y, L.graph, st.graph)

    for i, row in ipairs(st.rows) do
        local items = {}
        for _, b in ipairs(row) do items[#items + 1] = { b.id, b.label, b.style or (b.enabled == false and "disabled") or "normal" } end
        if L.large then
            for _, r in ipairs(Topbar.icon_row(bb, x + pad, y + L.rows.y, sw - 2 * pad, L.rows.h, View.icon_items(items))) do
                self.rects[#self.rects + 1] = r
            end
            goto continue
        end
        for _, r in ipairs(Kit.button_row(bb, x + pad, y + L.rows.y + (i - 1) * (L.rows.h + L.rows.gap), sw - 2 * pad, L.rows.h, items, Kit.dp(4))) do
            self.rects[#self.rects + 1] = r
        end
        ::continue::
    end
end

--[[ On the Elipsa the row is icons: the steps (first, back 10, previous, next, forward 10, last), the error jumps, Play
     and More. Back is in the strip, so it is dropped here. `items` are { id, label, style }. ]]
function View.icon_items(items)
    local by = {}
    for _, it in ipairs(items) do by[it[1]] = it end
    local out = {}
    local function put(id, label, like)
        local it = by[id]
        if not it and like then it = { id, label, like[3] == "disabled" and "disabled" or "normal" } end
        if it then out[#out + 1] = it end
    end
    put("first"); put("back10", "-10", by.prev); put("prev"); put("next"); put("ahead10", "+10", by.next); put("last")
    put("prev_error"); put("next_error"); put("play"); put("more")
    return out
end

function View:update() UIManager:setDirty(self, "ui") end

function View:onTap(_, ges)
    local p, L, c = ges.pos, self.lay, self.controller
    if not L then return true end
    if not L.large and p.y < L.head.h and p.x < Kit.dp(90) then return self:close() end
    for _, r in ipairs(self.rects) do
        if p.x >= r.x and p.x < r.x + r.w and p.y >= r.y and p.y < r.y + r.h then
            if r.enabled == false then return true end
            if r.id == "back" then return self:close() end
            if r.id == "home" then if Topbar.hooks.home then Topbar.leave(self, Topbar.hooks.home) end; return true end
            if r.id == "goto" then Topbar.goto_menu(function(fn) Topbar.leave(self, fn) end); return true end
            c:button(r.id)
            self:update()
            return true
        end
    end
    local g = L.graph
    if p.x >= g.x and p.x < g.x + g.w and p.y >= g.y and p.y < g.y + g.h then
        c:goto_move(View.graph_move(g, p.x, self.st.graph.total))
        self:update()
        return true
    end
    local B = L.board
    if p.x >= B.x and p.x < B.x + B.size and p.y >= B.y and p.y < B.y + B.size then
        local col, row = BoardView.point_at(self.board_lay, p.x - B.x, p.y - B.y)
        if col then c:board_tap(col, row); self:update() end
    end
    return true
end

function View:onClose() return self:close() end

function View:close()
    if self.controller:back() == false then self:update(); return true end    -- could not save: stay
    self.closed = true
    UIManager:close(self)
    UIManager:setDirty("all", "full")
    if self.on_close then self.on_close() end
    return true
end

return View

--[[
    goreader/ui/reviewscreen.lua - looking through a saved game (the Elipsa 2E): Saved games, and a Dragon Go Server game that is
    not waiting on you.

    From the top: one bar (Back, Home, the two players with their ranks and the stones they have taken, and the menu), one line
    (move number, last move, what it was called), the board, a panel that is either the game TREE or the COMMENTARY, and ONE
    row of buttons:

        back 1 | back all | back 10 | play from here | MORE | TREE / COMMENT | numbered moves | forward all | forward 1

    The tree is the one of Try moves: stones in turn, the move you are at a little larger with its number, kept in the middle of
    the panel while there is more game on both sides of it. Two fingers drag it, pinching zooms it, a tap on a stone goes there.
    The commentary scrolls with one finger, up and down; two fingers tapped on it open all the commentary of the game in a window.
    Press and hold the numbered-moves button to choose between the last ten moves (to begin with) and all of them.
    The strips at the two sides of the board carry a light grey chevron: a tap there steps back or forward one move.
    With the commentary showing, the buttons that walk the game give way to the ones that write on it: flag the move (! ?), the
    note, a branch's name, back to the main line, all the commentary, TREE; and a tap on the commentary opens the box to write in.

    It is a view: the game, its notes and its variations are kept by a ReviewController (ui/review_controller.lua), which it asks
    for the state to draw and tells what was pressed.

        UIManager:show(ReviewScreen:new{ controller = ReviewController, on_close = function() end,
                                         choose = function(title, choices, cb) end, show_text = function(title, text) end })
--]]

local InputContainer = require("ui/widget/container/inputcontainer")
local GestureRange   = require("ui/gesturerange")
local UIManager      = require("ui/uimanager")
local Geom           = require("ui/geometry")
local Screen         = require("device").screen
local Kit            = require("goreader.ui.kit")
local BoardView      = require("goreader.ui.boardview")
local Topbar         = require("goreader.ui.topbar")
local TreeLayout     = require("goreader.ui.treelayout")
local TreeGestures   = require("goreader.ui.treegestures")
local Model          = require("goreader.ui.gamemodel")
local Analysis       = require("goreader.core.analysis")
local Last           = require("goreader.ui.lastmove")
local AnalysisView   = require("goreader.ui.analysisview")

local View = InputContainer:extend{ name = "goreader_reviewscreen", covers_fullscreen = true, controller = nil, on_close = nil }

local clamp = Kit.clamp
local BAR_CELLS = 2.2                          -- the start bar of the tree: this many cells wide, as tall as the tree
local PANEL_MIN_MM = 40                        -- the least room for the tree or the commentary: the board gets the width first
local SIDE_MM = 4.5                            -- the strip at each side of the board, with its small light grey chevron

-- ---------------------------------------------------------------------------
-- Layout (pure)
-- ---------------------------------------------------------------------------

function View.layout(sw, sh, mm, side_on)
    local pad = mm(1.5)
    local L = { pad = pad }
    local y = 0
    L.strip = { y = y, h = Topbar.height(mm) }; y = y + L.strip.h
    L.status = { y = y, h = mm(8) }; y = y + L.status.h
    local row_h = mm(13)
    L.buttons = { x = pad, y = sh - row_h - pad, w = sw - 2 * pad, h = row_h }
    L.side = (side_on ~= false) and mm(SIDE_MM) or 0              -- a strip each side of the board: a tap there steps back / forward (Settings can turn it off)
    local board = math.min(sw - 2 * pad - 2 * L.side, L.buttons.y - y - mm(PANEL_MIN_MM) - mm(2))
    L.board = { x = math.floor((sw - board) / 2), y = y, size = board }; y = y + board + mm(1)
    L.panel = { x = pad, y = y, w = sw - 2 * pad, h = L.buttons.y - y - mm(1), cell = mm(8.4) }
    return L
end

-- ---------------------------------------------------------------------------
-- Widget
-- ---------------------------------------------------------------------------

function View:init()
    self.sw, self.sh = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.sw, h = self.sh }
    self.side_on = View.side_enabled()
    local P = View.layout(self.sw, self.sh, Kit.mm, self.side_on).panel
    self.panel_geom = Geom:new{ x = P.x, y = P.y, w = P.w, h = P.h }
    self.ges_events = TreeGestures.events(self.panel_geom)               -- two fingers: drag the tree, pinch it
    self.ges_events.Tap = { GestureRange:new{ ges = "tap", range = self.dimen } }
    self.ges_events.Hold = { GestureRange:new{ ges = "hold", range = self.dimen } }
    self.ges_events.CommentSwipe = { GestureRange:new{ ges = "swipe", range = self.panel_geom } }
    self.ges_events.CommentTwoTap = { GestureRange:new{ ges = "two_finger_tap", range = self.panel_geom } }
    self.key_events = {                                          -- the Forma's page buttons; a reader without them is unaffected
        Close = { { "Back" } },
        Next = { { { "RPgFwd", "LPgFwd" } }, event = "NavKey", args = "next" },
        Prev = { { { "RPgBack", "LPgBack" } }, event = "NavKey", args = "prev" },
    }
    self.view = self.view or "tree"
    self.zoom, self.manual, self.c0, self.r0, self.cscroll = 1, false, 0, 0, 0
    self.rects, self.nodes = {}, {}
    self.choose = self.choose or function() end
    self.show_text = self.show_text or function() end
    self.controller.on_change = function() self:update() end
    local model = self.controller.model
    self.has_analysis = (model:has_analysis() or Analysis.is_sensei(model.game)) and true or false      -- an engine has looked at the game
    if self.view == "analysis" and not self.has_analysis then self.view = "tree" end
end

-- Settings > Board-side moves
function View.side_enabled()
    local ok, Env = pcall(require, "goreader.app.env")
    return not ok or Env.side_move_on()
end

function View:getSize() return self.dimen end

function View:onShow()
    UIManager:setDirty(self, "full")
    return true
end

function View:update()
    if self.closed then return end
    UIManager:setDirty(self, "ui")
end

-- ---------------------------------------------------------------------------
-- The bar: the players
-- ---------------------------------------------------------------------------

local function rect_of(rects, id) for _, r in ipairs(rects) do if r.id == id then return r end end end

-- Name and rank, the stones taken: "Alice 9k  x2"
local function player_text(p)
    local t = p.name or "?"
    if (p.rank or "") ~= "" then t = t .. " " .. p.rank end
    return t
end

function View:_paint_players(bb, x, y, st, left, right, to_move)
    local mm = Kit.mm
    local cy = y + Topbar.height() / 2
    local px = mm(4.1)
    local half = math.floor((right - left) / 2)
    local r = mm(1.7)
    local function side(x0, w, colour, p)
        local active = (to_move == colour)                               -- whose turn it is: a black box, white writing
        if active then Kit.fill(bb, x0 - mm(1.2), y + mm(1.1), w + mm(1.6), Topbar.height() - mm(2.2), Kit.BLACK) end
        local cx = x0 + r
        local ring = math.max(2, math.floor(r * 0.2))
        if active then
            bb:paintCircle(cx, cy, r, Kit.WHITE)                         -- on black: Black's stone is a dark disc in a white ring, White's a white disc
            if colour == "B" then bb:paintCircle(cx, cy, r - ring, Kit.BLACK) end
        else
            bb:paintCircle(cx, cy, r, Kit.BLACK)
            if colour == "W" then bb:paintCircle(cx, cy, r - ring, Kit.WHITE) end
        end
        local cap = "  \195\151" .. tostring(p.captures or 0)
        local cap_w = Kit.text_width(bb, cap, px, true)
        local name = Kit.fit(bb, player_text(p), px, w - 2 * r - mm(2.2) - cap_w, true)
        local tx = x0 + 2 * r + mm(1.2)
        Kit.text_left(bb, tx, cy, name, px, active and Kit.WHITE or Kit.BLACK, true)
        Kit.text_left(bb, tx + Kit.text_width(bb, name, px, true), cy, cap, px, active and Kit.WHITE or Kit.DARK, true)
    end
    side(left, half - mm(6), "B", st.black)
    side(left + half + mm(6), half - mm(6), "W", st.white)
    Kit.text_centered(bb, left + half, cy, "vs", px * 0.9, Kit.GRAY, true)
end

-- ---------------------------------------------------------------------------
-- The tree
-- ---------------------------------------------------------------------------

function View:_paint_tree(bb, x, y, T, st)
    local game = self.controller.model.game
    local layout = TreeLayout.build(game)
    -- a tree of few lines gets bigger stones (up to 13 mm) instead of a mostly empty panel; with branches they shrink back
    local base = clamp(math.floor(T.h / layout.rows), T.cell, Kit.mm(13))
    local cell = TreeGestures.cell_for(base, self.zoom)
    local bar_w = math.floor(T.cell * BAR_CELLS)
    local rows = math.max(1, math.floor(T.h / cell))
    local cols = math.max(2, math.floor((T.w - bar_w) / cell))
    local tx, ty = x + T.x, y + T.y
    self.nodes = {}
    Kit.fill(bb, tx, ty - Kit.mm(0.5), T.w, 2, Kit.LIGHT)

    local maxcol = 0
    for _, n in ipairs(layout.nodes) do if n.col > maxcol then maxcol = n.col end end
    local max_c0, max_r0 = math.max(0, maxcol - cols), math.max(0, layout.rows - rows)
    local cur = layout.index[game.current] or 1
    local here = layout.nodes[cur]

    -- Keep the move you are at in the middle, with the tree running on both sides of it, until the tree is moved by hand; the
    -- tree ends where the game does (the last move is then at the right, and the one at move 68 of 68 is the last stone)
    if game.current ~= self._seen then self._seen, self.manual = game.current, false end
    if not self.manual then
        self.c0 = here.col - math.floor(cols / 2)
        if here.row < self.r0 then self.r0 = here.row end
        if here.row > self.r0 + rows - 1 then self.r0 = here.row - rows + 1 end
    end
    self.c0, self.r0 = clamp(self.c0, 0, max_c0), clamp(self.r0, 0, max_r0)
    self.tg = { base = base, cell = cell, bar_w = bar_w, tx = tx + bar_w, ty = ty, first_col = 1, area_w = T.w - bar_w, area_h = T.h,
                ncols = maxcol, nrows = layout.rows, rows = rows, cols = cols, max_c0 = max_c0, max_r0 = max_r0 }
    self.tree_region = Geom:new{ x = tx, y = ty - Kit.mm(1), w = T.w, h = T.h + Kit.mm(1) }

    local function cx(col) return tx + bar_w + math.floor((col - self.c0 - 0.5) * cell) end
    local function cy(row) return ty + math.floor((row - self.r0) * cell + cell / 2) end
    local function shown_row(row) return row >= self.r0 and row <= self.r0 + rows - 1 end
    local function shown_col(col) return col - self.c0 >= 1 and col - self.c0 <= cols end
    local lw = math.max(3, Kit.mm(0.4))

    -- the start: a tall bar the whole height of the panel; a tap on it goes back to the first position
    local bar = { x = tx, y = ty, w = bar_w, h = T.h }
    self.tree_bar = bar
    Kit.fill(bb, bar.x, bar.y, bar.w, bar.h, Kit.BLACK)
    if game.current == game.root then Kit.border(bb, bar.x + 5, bar.y + 5, bar.w - 10, bar.h - 10, 3, Kit.WHITE) end
    Kit.text_centered(bb, bar.x + bar.w / 2, bar.y + bar.h / 2, "START", Kit.mm(3.2), Kit.WHITE, true)

    for _, n in ipairs(layout.nodes) do                                  -- the lines first
        local p = n.parent and layout.nodes[n.parent]
        if p then
            if p.col == 0 then
                if shown_row(n.row) and shown_col(n.col) then
                    Kit.fill(bb, tx + bar_w, cy(n.row) - lw / 2, cx(n.col) - (tx + bar_w), lw, Kit.BLACK)
                end
            else
                local parent_shown = shown_col(p.col)
                if parent_shown and n.row > p.row then
                    local top_row, bottom_row = math.max(p.row, self.r0), math.min(n.row, self.r0 + rows - 1)
                    if bottom_row >= top_row then Kit.fill(bb, cx(p.col) - lw / 2, cy(top_row), lw, cy(bottom_row) - cy(top_row), Kit.BLACK) end
                end
                if shown_row(n.row) and shown_col(n.col) then
                    local from = parent_shown and cx(p.col) or (tx + bar_w)
                    Kit.fill(bb, from, cy(n.row) - lw / 2, cx(n.col) - from, lw, Kit.BLACK)
                end
            end
        end
    end

    local r = math.floor(cell * 0.38)
    local ring = math.max(3, math.floor(cell * 0.1))
    local edge = math.max(2, math.floor(r * 0.12))
    local function stone(nx, ny, rr, n, number_scale)
        bb:paintCircle(nx, ny, rr, Kit.BLACK)
        if n.color == "W" then bb:paintCircle(nx, ny, rr - edge, Kit.WHITE) end
        local label = tostring(n.number)
        local ink = n.color == "B" and Kit.WHITE or Kit.BLACK
        Kit.text_centered(bb, nx, ny, label, math.floor(rr * (#label > 2 and 0.8 or 0.95) * number_scale), ink, true)
    end
    for i, n in ipairs(layout.nodes) do
        if n.node ~= game.root and shown_row(n.row) and shown_col(n.col) then
            local nx, ny = cx(n.col), cy(n.row)
            if i == cur then
                local big = math.floor(r * 1.22)                         -- the move you are at: a little larger, ringed
                bb:paintCircle(nx, ny, big + ring, Kit.BLACK); bb:paintCircle(nx, ny, big + math.floor(ring / 3), Kit.WHITE)
                stone(nx, ny, big, n, 1.05)
            else
                stone(nx, ny, r, n, 1)
            end
            local j = Model.judgement_of(n.node)
            local sym = j and j.symbol or self:_flag_of(n.node)
            if sym then
                local bx, by, br = nx + math.floor(r * 0.9), ny - math.floor(r * 0.7), math.floor(r * 0.55)
                bb:paintCircle(bx, by, br, Kit.BLACK); bb:paintCircle(bx, by, br - edge, Kit.WHITE)
                Kit.text_centered(bb, bx, by, sym, math.floor(br * 1.3), Kit.BLACK, true)
            end
            self.nodes[#self.nodes + 1] = { x = nx - cell / 2, y = ny - cell / 2, w = cell, h = cell, node = n.node }
        end
    end

    self.more_up, self.more_down = nil, nil                              -- more lines than room: say so, a tap moves the window
    local function pager(label, py)
        local pxs = Kit.mm(3.4)
        local w = Kit.text_width(bb, label, pxs, true) + Kit.mm(5)
        local rx = tx + T.w - w
        Kit.fill(bb, rx, py, w, Kit.mm(6), Kit.WHITE); Kit.border(bb, rx, py, w, Kit.mm(6), 2, Kit.BLACK)
        Kit.text_centered(bb, rx + w / 2, py + Kit.mm(3), label, pxs, Kit.BLACK, true)
        return { x = rx - Kit.mm(2), y = py - Kit.mm(1), w = w + Kit.mm(2), h = Kit.mm(8) }
    end
    if self.r0 > 0 then self.more_up = pager(self.r0 .. " more above", ty) end
    local below = layout.rows - self.r0 - rows
    if below > 0 then self.more_down = pager(below .. " more below", ty + T.h - Kit.mm(6)) end
end

-- ---------------------------------------------------------------------------
-- The commentary
-- ---------------------------------------------------------------------------

-- The text wrapped to the panel: a list of lines (a blank line between paragraphs)
function View:_comment_lines(bb, text, px, w)
    local out = {}
    for para in (text .. "\n"):gmatch("(.-)\n") do
        if para:match("%S") then
            for _, l in ipairs(Kit.wrap(bb, para, px, w, false)) do out[#out + 1] = l end
        else
            out[#out + 1] = ""
        end
    end
    while out[#out] == "" do out[#out] = nil end
    return out
end

function View:_paint_comment(bb, x, y, T, st)
    local px = Kit.mm(4.3)
    local lh = math.floor(px * 1.4)
    local pad = Kit.mm(1.5)
    local tx, ty = x + T.x, y + T.y
    self.tg = nil                                                        -- the tree's gestures do nothing here
    Kit.fill(bb, tx, ty - Kit.mm(0.5), T.w, 2, Kit.LIGHT)
    local text = st.comment or ""
    if self.has_analysis and self.controller.model:move_number() == 0 then          -- the start of the game: how the engine saw it
        local b, w = self:error_summary()
        text = "AI review  -  " .. b .. ".  " .. w .. ".  (Blunders are marked X, mistakes !.)" .. (text ~= "" and ("\n\n" .. text) or "")
    end
    if text == "" then
        Kit.text_left(bb, tx + pad, ty + Kit.mm(5), "No comment on this move.", Kit.mm(3.9), Kit.GRAY, false)
        self.cscroll, self.c_lines, self.c_visible = 0, 0, 0
        return
    end
    local lines = self:_comment_lines(bb, text, px, T.w - 2 * pad - Kit.mm(3))
    local visible = math.max(1, math.floor((T.h - Kit.mm(1)) / lh))
    self.cscroll = clamp(self.cscroll, 0, math.max(0, #lines - visible))
    self.c_lines, self.c_visible = #lines, visible
    for i = 1, visible do
        local l = lines[self.cscroll + i]
        if not l then break end
        Kit.text_left(bb, tx + pad, ty + Kit.mm(1) + (i - 0.5) * lh, l, px, Kit.BLACK, false)
    end
    if #lines > visible then                                             -- a thin bar on the right: where in the text this is
        local bx, bh = tx + T.w - Kit.mm(1.6), T.h - Kit.mm(2)
        Kit.fill(bb, bx, ty + Kit.mm(1), 3, bh, Kit.LIGHT)
        local th = math.max(Kit.mm(4), math.floor(bh * visible / #lines))
        local tyy = ty + Kit.mm(1) + math.floor((bh - th) * self.cscroll / math.max(1, #lines - visible))
        Kit.fill(bb, bx - 1, tyy, 5, th, Kit.DARK)
    end
end

-- All the commentary of the game, move by move (the main line and every branch)
function View:all_commentary()
    local game = self.controller.model.game
    local layout = TreeLayout.build(game)
    local out = {}
    for _, n in ipairs(layout.nodes) do
        local c = n.node:get("C", "")
        if c:match("%S") then
            local head = n.node == game.root and "Start" or ("Move " .. n.number .. (n.color == "B" and " (Black)" or " (White)"))
            out[#out + 1] = head .. ":\n" .. c
        end
    end
    return #out > 0 and table.concat(out, "\n\n") or "There is no commentary in this game."
end

-- ---------------------------------------------------------------------------
-- What the engine thought of a move: "X" on a blunder, "!" on a mistake (on the stone, and in the tree)
-- ---------------------------------------------------------------------------

local FLAG = { blunder = "X", mistake = "!" }
View.FLAG = FLAG

function View:_flag_of(node)
    local e = self.err_map and self.err_map[node]
    return e and FLAG[e.kind] or nil
end

-- Put the flag of the move just played on its stone; the engine's better moves are drawn as squares with a letter, not as stones
function View:_flag_errors(st)
    local board = st.board
    for _, c in ipairs(board.candidates or {}) do c.hint = true end
    local last = board.last
    local flag = last and last.col and self:_flag_of(self.controller.model.game.current)
    if flag then
        local marks = {}
        for _, m in ipairs(board.marks or {}) do marks[#marks + 1] = m end
        marks[#marks + 1] = { kind = "LB", col = last.col, row = last.row, text = flag }
        board.marks = marks
    end
end

-- ---------------------------------------------------------------------------
-- The analysis: the lead move by move, the errors on it
-- ---------------------------------------------------------------------------

-- What the graph needs: the lead at each analysed move (our engine's, or AI Sensei's where it states one), the game's length, where
-- we are on the main line, the major errors
function View:_analysis_data()
    local c = self.controller
    local game = c.model.game
    local sensei = Analysis.sensei(game)
    local scores, total = {}, 0
    for _, p in ipairs(Analysis.series(game)) do if p.score then scores[p.move] = p.score end end
    for move, lead in pairs(sensei and sensei.scores or {}) do scores[move] = lead end
    local node = game.root
    while node and node.children[1] and not node.children[1].props[Model.PLAYED] do
        node = node.children[1]
        if node:move() then total = total + 1 end
    end
    local errors = sensei and sensei.errors or Analysis.errors(c.model:reviews())
    return { scores = scores, total = total, cursor = c.model:main_line_move(), errors = errors }
end

-- Go to the position before an error (the move that was wrong is the next one); direction 1 = the next error, -1 = the one before
function View:_goto_error(direction)
    local data = self:_analysis_data()
    local here, pick = data.cursor, nil
    for _, e in ipairs(data.errors) do
        if direction > 0 and e.move - 1 > here and (not pick or e.move < pick.move) then pick = e
        elseif direction < 0 and e.move - 1 < here and (not pick or e.move > pick.move) then pick = e end
    end
    if pick then self.controller.model.game:go_to_node(pick.node.parent) end
    return pick ~= nil
end

local FLAG_NOTE = { blunder = " (marked X)", mistake = " (marked !)", inaccuracy = "" }
local KIND_WORD = { blunder = "a blunder", mistake = "a mistake", inaccuracy = "an inaccuracy" }

-- How many errors each side made, in words: "Black: 1 blunder, 2 mistakes"
function View:error_summary()
    local counts = { B = {}, W = {} }
    for _, e in ipairs((self.adata or self:_analysis_data()).errors) do
        counts[e.color] = counts[e.color] or {}
        counts[e.color][e.kind] = (counts[e.color][e.kind] or 0) + 1
    end
    local function line(color)
        local parts = {}
        for _, k in ipairs({ "blunder", "mistake", "inaccuracy" }) do
            local n = counts[color][k]
            if n then parts[#parts + 1] = n .. " " .. k .. (n > 1 and "s" or "") end
        end
        return (color == "B" and "Black: " or "White: ") .. (#parts > 0 and table.concat(parts, ", ") or "no major errors")
    end
    return line("B"), line("W")
end

-- The sentences under the graph: only about the side to play. Who it is; if the move the game played here is an error, that; then the
-- engine's suggested plays (A, B ... are the squares on the board, so no coordinates are given).
function View:_analysis_lines(st)
    local game = self.controller.model.game
    local lines = {}
    local to_play = st.to_move == "B" and "Black" or "White"
    local nxt = game.current.children[1]
    if not nxt and #(st.board.candidates or {}) == 0 then return lines end          -- the end of the game
    local err = nxt and self.err_map and self.err_map[nxt]
    local first = to_play .. " to play"
    if err then first = first .. " - the move played here was " .. KIND_WORD[err.kind] .. FLAG_NOTE[err.kind] end
    lines[#lines + 1] = first .. "."
    local cands = st.board.candidates or {}
    if #cands > 0 then
        local best = cands[1].score
        local parts = {}
        for _, cd in ipairs(cands) do
            local d = ""
            if cd.score and best then
                local diff = (st.to_move == "B") and (best - cd.score) or (cd.score - best)       -- points given up against the best
                diff = math.abs(diff)
                d = diff < 0.05 and " (best)" or string.format(" (%.1f points)", diff)
            elseif cd.winrate then d = string.format(" (%d%%)", math.floor(cd.winrate * 100 + 0.5)) end
            parts[#parts + 1] = cd.label .. d
        end
        lines[#lines + 1] = "Suggested plays - " .. table.concat(parts, ", ")
    end
    return lines
end

function View:_paint_analysis(bb, x, y, T, st)
    self.tg = nil
    local data = self.adata or self:_analysis_data()
    local pad = Kit.mm(1.5)
    local px = Kit.mm(3.7)
    local lh = math.floor(px * 1.4)
    local w = T.w - 2 * pad
    local text = {}
    for _, para in ipairs(self:_analysis_lines(st)) do
        for _, l in ipairs(Kit.wrap(bb, para, px, w, false)) do text[#text + 1] = l end
    end
    local room = math.floor(T.h * 0.5)                                    -- the graph keeps at least half of the panel
    local lines_fit = math.max(1, math.floor((room - Kit.mm(2)) / lh))
    local shown = math.min(#text, lines_fit)
    local text_h = shown * lh + Kit.mm(2)
    local g = { x = T.x + pad, y = T.y + Kit.mm(1.5), w = w, h = math.max(Kit.mm(14), T.h - text_h - Kit.mm(8)) }
    self.graph_rect, self.graph_total = { x = x + g.x, y = y + g.y, w = g.w, h = g.h }, data.total
    if data.total < 1 or next(data.scores) == nil then
        Kit.text_left(bb, x + T.x + pad, y + T.y + Kit.mm(5), "The engine's notes in this game have no score to draw.", Kit.mm(3.9), Kit.GRAY, false)
    else
        AnalysisView._paint_graph({}, bb, x, y, g, data)
    end
    local ty = y + T.y + g.h + Kit.mm(8)
    for i = 1, shown do Kit.text_left(bb, x + T.x + pad, ty + (i - 0.5) * lh, text[i], px, Kit.BLACK, false) end
end

-- ---------------------------------------------------------------------------
-- The sides of the board: light grey chevrons that say a tap there steps back or forward one move
-- ---------------------------------------------------------------------------

function View:_can_step()
    local cur = self.controller.model.game.current
    return cur.parent ~= nil, cur.children[1] ~= nil
end

function View:_paint_sides(bb, x, y, B)
    if not self.side_on then return end
    local can_prev, can_next = self:_can_step()
    local g = math.min(B.x - Kit.mm(1.2), Kit.mm(5.5))
    if g < Kit.mm(2.5) then return end
    local cy = y + B.y + math.floor((B.size - g) / 2)
    if can_prev then Topbar.glyph(bb, "chevron_left", x + math.floor((B.x - g) / 2), cy, g, Kit.MID) end
    if can_next then Topbar.glyph(bb, "chevron_right", x + B.x + B.size + math.floor((self.sw - B.x - B.size - g) / 2), cy, g, Kit.MID) end
end

-- ---------------------------------------------------------------------------
-- The buttons
-- ---------------------------------------------------------------------------

-- The three panels as one control: TREE | COMMENT | ANALYSIS (the last only when an engine has looked at the game). The one showing is
-- dark, the others grey: it says which panel this is, and that the others can be had with a tap.
function View:_view_item()
    local segs = { { id = "tree", label = "TREE" }, { id = "comment", label = "COMMENT" } }
    if self.has_analysis then segs[#segs + 1] = { id = "analysis", label = "ANALYSIS" } end
    return { id = "view", segments = segs, active = self.view, weight = (#segs == 3) and 2.7 or 1.9, enabled = true }
end

-- left to right; each is as wide as the others (a button can ask for more: `weight`)
function View:button_items(st)
    local c = self.controller
    local cur = c.model.game.current
    local can_prev, can_next = cur.parent ~= nil, cur.children[1] ~= nil
    if self.view == "analysis" then
        -- the analysis: from error to error, the engine's better moves on the board, and back to the tree
        local data = self:_analysis_data()
        local before, after = false, false
        for _, e in ipairs(data.errors) do
            if e.move - 1 < data.cursor then before = true end
            if e.move - 1 > data.cursor then after = true end
        end
        return {
            { id = "prev_error", label = "< ERROR", enabled = before },
            { id = "next_error", label = "ERROR >", enabled = after },
            { id = "prev", glyph = "chevron_left", enabled = can_prev },
            { id = "next", glyph = "chevron_right", enabled = can_next },
            { id = "cands", label = "HINTS", enabled = true, on = c.model.show_candidates and true or false },
            { id = "mark", glyph = "flag", enabled = c.choose_mark ~= nil and can_prev },
            self:_view_item(),
            { id = "numbers", glyph = "numbers", enabled = true, on = c.show_numbers and true or false },
        }
    end
    if self.view == "comment" then
        -- reading the commentary: the buttons that move through the game give way to the ones that write on it (the sides of the
        -- board step back and forward). TREE goes back to the tree and its buttons.
        local off_main = not c.model:on_main_line()
        return {
            { id = "mark", glyph = "flag", enabled = c.choose_mark ~= nil and can_prev },            -- flag this move: ! ? !? ...
            { id = "note", glyph = "notepad", enabled = true },                                      -- write the comment
            { id = "label", label = "LABEL", enabled = c.ask_branch_name ~= nil and off_main },      -- name the branch
            { id = "mainline", label = "MAIN", enabled = off_main },                                 -- back to the main line
            { id = "allcomments", label = "ALL", enabled = true },                                   -- every comment of the game
            self:_view_item(),
            { id = "numbers", glyph = "numbers", enabled = true, on = c.show_numbers and true or false },
        }
    end
    local row = {
        { id = "prev", glyph = "chevron_left", enabled = can_prev },
        { id = "first", glyph = "first", enabled = can_prev },
        { id = "back10", glyph = "back10", enabled = can_prev },
        -- Play replays the game from here, a move every few seconds (and is a pause button while it does); at the end it begins again
        { id = "play", glyph = self.auto and "pause" or "play", enabled = true, on = self.auto and true or false },
    }
    if c.try_moves then row[#row + 1] = { id = "tryout", glyph = "thought", caption = "Play out", enabled = true } end   -- a game waiting on the opponent
    for _, it in ipairs({
        { id = "more", glyph = "more", enabled = true, on = c.playing and true or false },               -- lit while a line is being played out
        self:_view_item(),
        { id = "numbers", glyph = "numbers", enabled = true, on = c.show_numbers and true or false },
        { id = "last", glyph = "last", enabled = can_next },
        { id = "next", glyph = "chevron_right", enabled = can_next },
    }) do row[#row + 1] = it end
    return row
end

function View:_paint_buttons(bb, x, y, B, st)
    local items = self:button_items(st)
    local gap = Kit.mm(1.2)
    local total = 0
    for _, it in ipairs(items) do total = total + (it.weight or 1) end
    local unit = (B.w - (#items - 1) * gap) / total
    local bx = x + B.x
    for _, it in ipairs(items) do
        local w = math.floor(unit * (it.weight or 1))
        local by, h = y + B.y, B.h
        if it.segments then
            Kit.border(bb, bx, by, w, h, 3, Kit.BLACK)
            local sw = math.floor(w / #it.segments)
            for k, seg in ipairs(it.segments) do
                local sx = bx + (k - 1) * sw
                local sel = seg.id == it.active
                Kit.fill(bb, sx + 3, by + 3, sw - ((k == #it.segments) and 6 or 3), h - 6, sel and Kit.BLACK or Kit.LIGHT)
                local px, room = Kit.mm(2.7), sw - Kit.mm(1.4)                -- a long word is drawn a little smaller, never cut
                local tw = Kit.text_width(bb, seg.label, px, true)
                if tw > room then px = math.max(Kit.mm(1.9), math.floor(px * room / tw)) end
                Kit.text_centered(bb, sx + sw / 2, by + h / 2, seg.label, px, sel and Kit.WHITE or Kit.GRAY, true)
                if k > 1 then Kit.fill(bb, sx, by + 3, 2, h - 6, Kit.BLACK) end
                self.rects[#self.rects + 1] = { id = "view_" .. seg.id, x = sx, y = by, w = sw, h = h, enabled = true }
            end
            bx = bx + w + gap
            goto continue
        end
        local ink = it.enabled and (it.on and Kit.WHITE or Kit.BLACK) or Kit.MID
        Kit.fill(bb, bx, by, w, h, it.on and Kit.BLACK or Kit.WHITE)
        Kit.border(bb, bx, by, w, h, 3, it.enabled and Kit.BLACK or Kit.LIGHT)
        if it.glyph and it.caption then
            local g = math.floor(h * 0.5)
            Topbar.glyph(bb, it.glyph, bx + math.floor((w - g) / 2), by + Kit.mm(0.8), g, ink)
            Kit.text_centered(bb, bx + w / 2, by + h - Kit.mm(2.3), it.caption, Kit.mm(3.0), ink, true)
        elseif it.glyph then
            local g = math.floor(h * 0.56)
            Topbar.glyph(bb, it.glyph, bx + math.floor((w - g) / 2), by + math.floor((h - g) / 2), g, ink)
        else
            Kit.text_centered(bb, bx + w / 2, by + h / 2, it.label, Kit.mm(3.0), ink, true)
        end
        self.rects[#self.rects + 1] = { id = it.id, x = bx, y = by, w = w, h = h, enabled = it.enabled }
        bx = bx + w + gap
        ::continue::
    end
end

-- ---------------------------------------------------------------------------
-- Painting
-- ---------------------------------------------------------------------------

function View:paintTo(bb, x, y)
    local L = View.layout(self.sw, self.sh, Kit.mm, self.side_on)
    self.lay, self.rects = L, {}
    Kit.fill(bb, x, y, self.sw, self.sh, Kit.WHITE)
    local st = self.controller:state()
    self.st = st
    self.adata, self.err_map = nil, {}
    if self.has_analysis then                                            -- the engine's view, worked out once for this picture
        self.adata = self:_analysis_data()
        for _, e in ipairs(self.adata.errors) do self.err_map[e.node] = e end
    end

    local strip = Topbar.paint(bb, x, y, self.sw, { title = "", back = true, home = true, goto_menu = true, icons = Topbar.section_icons(self) })
    for _, r in ipairs(strip) do self.rects[#self.rects + 1] = r end
    local home, menu = rect_of(strip, "home"), rect_of(strip, "wifi") or rect_of(strip, "goto")
    local left = (home and (home.x + home.w) or x) + Kit.mm(3)
    local right = (menu and menu.x or (x + self.sw)) - Kit.mm(3)
    self:_paint_players(bb, x, y, st, left, right, st.to_move)

    local line = st.counter or ""
    if self.controller.playing and not self.controller.message then
        line = line .. "  \194\183  Play it out: tap a point on the board to try a move  (" .. (st.to_move == "B" and "Black" or "White") .. " to play)"
    elseif (st.status or "") ~= "" then line = line .. "  \194\183  " .. st.status end
    Kit.text_left(bb, x + L.pad, y + L.status.y + L.status.h / 2, line, Kit.mm(4.2), Kit.BLACK, true, self.sw - 2 * L.pad)

    self:_flag_errors(st)
    local B = L.board
    self.board_lay = BoardView.layout(B.size, st.board.size, { coords = BoardView.show_coordinates() })
    BoardView.paint(bb, x + B.x, y + B.y, self.board_lay, st.board, { show_numbers = st.show_numbers, sprites = true })
    self:_paint_sides(bb, x, y, B)

    if self.view == "tree" then self:_paint_tree(bb, x, y, L.panel, st)
    elseif self.view == "analysis" then self:_paint_analysis(bb, x, y, L.panel, st)
    else self:_paint_comment(bb, x, y, L.panel, st) end
    self:_paint_buttons(bb, x, y, L.buttons, st)
end

-- ---------------------------------------------------------------------------
-- Input
-- ---------------------------------------------------------------------------

TreeGestures.install(View)

function View:do_back()
    local ok = true
    if self.controller.back then ok = self.controller:back() end
    if ok ~= false then self:close() else self:update() end
    return true
end

function View:onClose() return self:do_back() end

-- Home and the menu: leave the way Back does, then go
function View:_leave(fn)
    Topbar.leave(self, fn, function() if self.controller.back then return self.controller:back() end end)
end

-- ---------------------------------------------------------------------------
-- Play: the game replayed from where it is, a move at a time
-- ---------------------------------------------------------------------------

View.AUTOPLAY_SECONDS = 1.5

function View:_stop_auto()
    if not self.auto then return end
    self.auto = false
    if self._auto_fn then UIManager:unschedule(self._auto_fn); self._auto_fn = nil end
end

function View:_schedule_auto()
    self._auto_fn = function() self:_auto_step() end
    UIManager:scheduleIn(View.AUTOPLAY_SECONDS, self._auto_fn)
end

function View:_auto_step()
    self._auto_fn = nil
    if not self.auto or self.closed then return end
    local m = self.controller.model
    if m.game.current.children[1] then m:next() end
    if m.game.current.children[1] then self:_schedule_auto() else self.auto = false end     -- the end: it stops
    self:update()
end

function View:_toggle_auto()
    if self.auto then self:_stop_auto(); return end
    local c = self.controller
    c.playing = false                                                    -- not while a line is being played out
    if not c.model.game.current.children[1] then c.model:first() end     -- at the end: from the start
    self.auto = true
    self:_schedule_auto()
end

function View:more()
    local c = self.controller
    local st = self.st or c:state()
    local choices = {}
    choices[#choices + 1] = { "playout", c.playing and "Stop playing it out" or "Play it out  (tap the board to try moves)" }
    if c.choose_mark then choices[#choices + 1] = { "mark", "Mark this move  (! ?)" } end
    choices[#choices + 1] = { "note", "Note on this move" }
    if c.ask_branch_name and not st.main_line then choices[#choices + 1] = { "label", "Name this branch" } end
    if not st.main_line then choices[#choices + 1] = { "mainline", "Back to the main line" } end
    if c.playing then
        choices[#choices + 1] = { "pass", "Pass" }
        if c.model:can_undo() then choices[#choices + 1] = { "undo", "Undo the last move" } end
    end
    if c.chat then choices[#choices + 1] = { "chat", "Chat" } end
    if self.zoom ~= 1 or self.manual then choices[#choices + 1] = { "fit", "Show the tree where the game is" } end
    choices[#choices + 1] = { "close", "Close" }
    self.choose("More", choices, function(id)
        if not id or id == "close" then return end
        if id == "fit" then self.zoom, self.manual = 1, false
        elseif id == "playout" then self:_stop_auto(); c:button("play")       -- variations: the controller's play-out mode
        else c:button(id) end
        self:update()
    end)
end

-- Press and hold on the numbered moves: how many of the moves are numbered
function View:number_options()
    local c = self.controller
    local all = (c.number_span or 10) > 1000
    self.choose("Numbered moves", {
        { "ten", "The last 10 moves" .. (all and "" or "  (now)") },
        { "all", "All the moves" .. (all and "  (now)" or "") },
        { "close", "Close" },
    }, function(id)
        if id == "ten" then c.number_span = 10 elseif id == "all" then c.number_span = 100000 else return end
        c.show_numbers = true
        self:update()
    end)
end

-- A page button steps one move
function View:onNavKey(dir)
    self:_stop_auto()
    self.controller:button(dir == "next" and "next" or "prev")
    self:update()
    return true
end

function View:button(id)
    local c = self.controller
    if id ~= "play" and id ~= "more" then self:_stop_auto() end         -- anything else pressed: the replay stops
    if id:find("^view_") then                                  -- a tap on one of TREE | COMMENT | ANALYSIS
        local want = id:sub(6)
        if want == "analysis" and not self.has_analysis then want = "tree" end
        self.view = want
        self.cscroll, self.gest = 0, nil
    elseif id == "prev_error" or id == "next_error" then
        c.message = nil
        if not self:_goto_error(id == "next_error" and 1 or -1) then c.message = "No more errors that way." end
    elseif id == "cands" then c:button("cands")
    elseif id == "more" then self:more()
    elseif id == "mark" or id == "note" or id == "label" or id == "mainline" then c:button(id)
    elseif id == "allcomments" then self.show_text("Commentary", self:all_commentary())
    elseif id == "play" then self:_toggle_auto()
    elseif id == "tryout" then c:button("tryout")                       -- a game waiting on the opponent: think ahead
    elseif id == "back10" or id == "first" or id == "prev" or id == "next" or id == "last" or id == "numbers" then
        c:button(id)
    end
end

--[[ A tap on the board. While a line is being played out it plays the move. Otherwise a tap on a lettered point follows that
     variation, a tap on a stone does nothing, and a tap on an empty point asks whether to play it out (as in MORE); if so, the
     moves are logged as a variation in the game and the tapped move is the first of them. ]]
function View:_board_tap(col, row)
    local c = self.controller
    if c.playing then c:board_tap(col, row); self:update(); return end
    local b = c:state().board
    for _, v in ipairs(b.variations or {}) do
        if v.col == col and v.row == row then c:board_tap(col, row); self:update(); return end
    end
    if b.board and b.board[row] and b.board[row][col] then return end
    self:_stop_auto()
    self.choose("Log variations and play it out?\nThe moves you play are kept as a variation in this game.", {
        { "yes", "Yes, play it out" },
        { "no", "No" },
    }, function(id)
        if id ~= "yes" then return end
        c.playing = true
        c:board_tap(col, row)
        self:update()
    end)
end

function View:onTap(_, ges)
    local p, L = ges.pos, self.lay
    if not L then return true end
    if self.auto then                                                    -- a tap while the game plays stops it (the Pause button only that)
        self:_stop_auto()
        local pr = rect_of(self.rects, "play")
        if pr and Kit.inside(pr, p.x, p.y) then self:update(); return true end
    end
    for _, r in ipairs(self.rects) do
        if Kit.inside(r, p.x, p.y) then
            if r.enabled == false then return true end
            if r.id == "back" then return self:do_back() end
            if r.id == "home" then local home = self.home_action or Topbar.hooks.home; if home then self:_leave(home) end; return true end
            if r.id == "goto" then Topbar.goto_menu(function(fn) self:_leave(fn) end, self.section); return true end
            if r.id == "wifi" then Topbar.tap_wifi(self); return true end
            self:button(r.id)
            self:update()
            return true
        end
    end
    if self.view == "analysis" and self.graph_rect and Kit.inside(self.graph_rect, p.x, p.y) then       -- a tap on the graph: to that move
        self.controller.message = nil
        self.controller.model:goto_move(AnalysisView.graph_move(self.graph_rect, p.x, self.graph_total or 0))
        self:update()
        return true
    end
    if self.view == "comment" and Kit.inside(L.panel, p.x, p.y) then      -- a tap on the commentary: the box to write in, with the keyboard
        self.controller:button("note")
        return true
    end
    if self.view == "tree" then
        if self.tree_bar and Kit.inside(self.tree_bar, p.x, p.y) then
            self.controller.message = nil
            self.controller.model:first(); self.manual = false
            self:update()
            return true
        end
        if Kit.inside(self.more_up, p.x, p.y) then self.r0 = math.max(0, self.r0 - (self.tg and self.tg.rows or 4) + 1); self.manual = true; self:update(); return true end
        if Kit.inside(self.more_down, p.x, p.y) then self.r0 = self.r0 + (self.tg and self.tg.rows or 4) - 1; self.manual = true; self:update(); return true end
        for _, n in ipairs(self.nodes) do
            if Kit.inside(n, p.x, p.y) then
                self.controller.message = nil
                self.controller.model.game:go_to_node(n.node)
                self:update()
                return true
            end
        end
    end
    local B = L.board
    if p.x >= B.x and p.x < B.x + B.size and p.y >= B.y and p.y < B.y + B.size then
        local col, row = BoardView.point_at(self.board_lay, p.x - B.x, p.y - B.y)
        if col then self:_board_tap(col, row) end
    elseif self.side_on and p.y >= B.y and p.y < B.y + B.size and (p.x < B.x or p.x >= B.x + B.size) then       -- the side of the board: one move back or forward
        local can_prev, can_next = self:_can_step()
        if p.x < B.x and can_prev then self.controller:button("prev"); self:update()
        elseif p.x >= B.x + B.size and can_next then self.controller:button("next"); self:update() end
    end
    return true
end

function View:onHold(_, ges)
    local p = ges.pos
    for _, r in ipairs(self.rects or {}) do
        if r.id == "numbers" and Kit.inside(r, p.x, p.y) then self:number_options(); return true end
    end
    return true
end

-- One finger up or down on the commentary: it scrolls
function View:onCommentSwipe(_, ges)
    if self.view ~= "comment" or not self.c_lines then return true end
    local d = ges and ges.direction
    local page = math.max(1, (self.c_visible or 1) - 1)
    if d == "north" then self.cscroll = self.cscroll + page
    elseif d == "south" then self.cscroll = self.cscroll - page
    else return true end
    self.cscroll = clamp(self.cscroll, 0, math.max(0, self.c_lines - (self.c_visible or 1)))
    self:update()
    return true
end

-- Two fingers tapped on the commentary: all of it, in a window
function View:onCommentTwoTap()
    if self.view ~= "comment" then return true end
    self.show_text("Commentary", self:all_commentary())
    return true
end

function View:close()
    if self.closed then return true end
    self:_stop_auto()
    self.closed = true
    UIManager:close(self)
    UIManager:setDirty("all", "full")
    if self.on_close then Kit.safe(self.on_close) end
    return true
end

Topbar.network_handlers(View)

return View

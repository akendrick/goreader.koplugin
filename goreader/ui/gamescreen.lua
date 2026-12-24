--[[
    goreader/ui/gamescreen.lua - the full-screen game view used by Dragon Go
    Server, OGS, review and play. It draws what a controller describes and
    passes taps back; it knows nothing about any server.

    controller:state() returns
      { title, counter ("36 / 230"),
        black = { name, rank, captures, clock }, white = { ... }, to_move = "B"|"W",
        board = BoardView state, show_numbers = bool,
        status = "Your move (Black)", comment = "...",
        bottom = { kind = "buttons", rows = { { {id,label,style}, ... }, ... } }
              or { kind = "confirm", prompt = "...", buttons = { {id,label,style}, ... } },
              (the older form ok = "CONFIRM MOVE", cancel = "Cancel" still works)
        busy = bool }
    controller:board_tap(col, row)      controller:button(id)
    controller:back() -> true to close  controller:menu()  (optional)
    controller:tick(now) (optional, called about once a second while shown)

    The confirmation dialog sits directly below the board, which fades to 20%
    gray with the move being confirmed in full black (BoardView focus), or, for a
    controller that asks for it (BoardView cross), keeps its full strength with bold
    lines through the move.
    On the Elipsa a "‹ Back" button can start the first button row (for a controller that sets state.back_button, when the row has room for it).
--]]

local InputContainer = require("ui/widget/container/inputcontainer")
local GestureRange   = require("ui/gesturerange")
local UIManager      = require("ui/uimanager")
local Geom           = require("ui/geometry")
local Screen         = require("device").screen
local Kit            = require("goreader.ui.kit")
local BoardView      = require("goreader.ui.boardview")
local DeviceProfile  = require("goreader.app.device_profile")
local Topbar         = require("goreader.ui.topbar")

local GameScreen = InputContainer:extend{
    name = "goreader_gamescreen",
    controller = nil,
    on_close = nil,
    tick_seconds = 1,
    clock_seconds = 5,          -- how often the player bar's clocks are refreshed (only that strip)
}

-- ---------------------------------------------------------------------------
-- Layout (pure)
-- ---------------------------------------------------------------------------

--[[ sw, sh: screen; st: the controller's state (to know what is at the bottom);
     dp: function converting design pixels. Returns rectangles. ]]
function GameScreen.layout(sw, sh, st, dp)
    dp = dp or function(n) return n end
    local pad = dp(8)
    local r = { pad = pad, sw = sw, sh = sh }
    local y = 0
    r.header = { x = 0, y = y, w = sw, h = dp(44) }; y = y + r.header.h
    r.players = { x = 0, y = y, w = sw, h = dp(44) }; y = y + r.players.h

    local bottom = st.bottom or { kind = "buttons", rows = {} }
    local confirm_h = dp(150)
    local row_h, gap = (st.compact and dp(36) or dp(44)), dp(6)
    local rows = (bottom.kind == "buttons") and bottom.rows or {}
    local rows_h = (#rows > 0) and (#rows * (row_h + gap) + gap) or 0

    -- The board is as wide as the screen allows but never so tall that the
    -- confirmation dialog (or the status line and button row) would not fit
    -- below it. It keeps the same size in both modes so it never jumps.
    local status_h = dp(34)
    local reserve = (st.no_confirm and (rows_h + status_h) or math.max(confirm_h, rows_h + status_h)) + dp(8)
    local avail = sh - y - reserve
    local bpad = st.full_board and 0 or pad                 -- a full-width board has no margins and no A-T / 1-19 labels
    local board_w = math.min(sw - 2 * bpad, avail)
    local lay = BoardView.layout(board_w, (st.board and st.board.size) or 19, { coords = BoardView.show_coordinates() })
    r.board = { x = math.floor((sw - board_w) / 2), y = y + dp(4), w = board_w, h = lay.height, lay = lay }
    y = r.board.y + r.board.h + dp(4)

    if bottom.kind == "confirm" then
        r.confirm = { x = pad, y = y, w = sw - 2 * pad, h = confirm_h }
        r.confirm.prompt = { x = r.confirm.x, y = y, w = r.confirm.w, h = dp(56) }
        r.confirm.buttons = { x = r.confirm.x, y = y + dp(60), w = r.confirm.w, h = dp(82) }
        y = y + r.confirm.h
    else
        r.status = { x = pad, y = y, w = sw - 2 * pad, h = status_h }
        y = y + r.status.h
    end
    -- button rows hug the bottom edge
    r.rows = { x = pad, y = sh - rows_h + gap, w = sw - 2 * pad, h = row_h, count = #rows, gap = gap, band_y = sh - rows_h }
    local comment_h = (bottom.kind == "confirm") and 0 or math.max(0, (sh - rows_h) - y)
    r.comment = { x = pad, y = y, w = sw - 2 * pad, h = comment_h }
    return r
end

--[[ The same screen for the Elipsa 2E ("large" layout): everything is sized in millimetres (`mm`: millimetres to
     pixels), so buttons are easy to hit and the board gets as much as possible. The board is full width; what is left
     below it holds the status line, the last chat lines (when the controller gives `chat_lines`) and the button rows.
     Same rectangles as layout(), plus `large = true` and `comment.px` (the chat text size). ]]
function GameScreen.layout_large(sw, sh, st, mm)
    mm = mm or function(n) return math.floor(n * 8.937 + 0.5) end
    local pad = mm(1.5)
    local r = { pad = pad, sw = sw, sh = sh, large = true }
    local y = 0
    r.header = { x = 0, y = y, w = sw, h = Topbar.height(mm) }; y = y + r.header.h      -- the icon strip
    r.players = { x = 0, y = y, w = sw, h = mm(12) }; y = y + r.players.h        -- names big enough to read at arm's length

    local bottom = st.bottom or { kind = "buttons", rows = {} }
    local row_h, gap = (st.compact and mm(9.5) or mm(11)), mm(1)          -- tall enough for the icons
    local rows = (bottom.kind == "buttons") and bottom.rows or {}
    local rows_h = (#rows > 0) and (#rows * (row_h + gap) + gap) or 0
    local confirm_h = mm(19)
    local status_h = mm(6.5)
    local line_px = mm(4.2)
    local timeline_h = st.timeline and mm(7.5) or 0         -- the dots of the game, under the board
    local line_h = math.floor(line_px * 1.3)
    local comment_min = line_h + mm(1)                       -- room for at least one chat line

    -- full width unless the status, one chat line and the buttons (or the confirmation) would not fit below
    -- (the confirmation sits at the bottom, like the buttons, so the board keeps its size between the two)
    local one_row_h = row_h + 2 * gap
    local reserve = (st.no_confirm and (rows_h + status_h)
        or math.max(confirm_h + comment_min, math.max(rows_h, one_row_h) + status_h + comment_min)) + mm(1) + timeline_h
    local avail = sh - y - reserve
    local bpad = st.full_board and 0 or pad
    local board_w = math.min(sw - 2 * bpad, avail)
    local lay = BoardView.layout(board_w, (st.board and st.board.size) or 19, { coords = BoardView.show_coordinates() })
    r.board = { x = math.floor((sw - board_w) / 2), y = y + mm(0.5), w = board_w, h = lay.height, lay = lay }
    y = r.board.y + r.board.h + mm(0.5)
    if timeline_h > 0 and not (st.bottom and st.bottom.kind == "confirm") then
        r.timeline = { x = pad, y = y, w = sw - 2 * pad, h = timeline_h }
        y = y + timeline_h
    end

    local comment_bottom
    if bottom.kind == "confirm" then
        -- the confirmation at the bottom of the screen, where the buttons are; the chat has the room between it and the board
        local cy = sh - confirm_h - pad
        r.confirm = { x = pad, y = cy, w = sw - 2 * pad, h = confirm_h }
        r.confirm.prompt = { x = r.confirm.x, y = cy, w = r.confirm.w, h = mm(6.8) }
        r.confirm.buttons = { x = r.confirm.x, y = cy + mm(7), w = r.confirm.w, h = mm(12) }
        comment_bottom = cy - mm(1)
    else
        r.status = { x = pad, y = y, w = sw - 2 * pad, h = status_h }
        y = y + r.status.h
    end
    r.rows = { x = pad, y = sh - rows_h + gap, w = sw - 2 * pad, h = row_h, count = #rows, gap = gap, band_y = sh - rows_h }
    local comment_h = math.max(0, (comment_bottom or (sh - rows_h)) - y)
    r.comment = { x = pad, y = y, w = sw - 2 * pad, h = comment_h, px = line_px }
    return r
end

-- ---------------------------------------------------------------------------
-- Widget
-- ---------------------------------------------------------------------------

--[[ On the Elipsa the first row of buttons becomes a row of icons, as in a Go app: the steps through a game (first, back
     10, previous, next, forward 10, last), then Pass / Chat / Refresh and the like, then a "More" icon that holds the rest
     (Note, Tree, Main line, Mistake, Hints ...). The move counter stays in the strip along the top. Returns a copy of
     the controller's state with the first row rewritten and `more` listing what went into the menu; unchanged for the
     Forma, and for rows without a full set of step buttons. ]]
local NAV = { "first", "back10", "prev", "next", "ahead10", "last" }
local MORE_ID = { note = true, tree = true, mainline = true, mistake = true, cands = true, save = true }
local MORE_NAME = { note = "Note", tree = "Game tree", mainline = "Back to the main line", mistake = "Next mistake",
                    cands = "Hints", save = "Save" }
function GameScreen.with_strip(st)
    local b = st and st.bottom
    if not (b and b.kind == "buttons") then return st end
    local out = {}
    for k, v in pairs(st) do out[k] = v end
    out.back_button = nil                                -- the strip has the Back button
    local first = b.rows and b.rows[1]
    if not first then return out end
    local have = {}
    for _, btn in ipairs(first) do have[btn.id] = btn end
    if not (have.first and have.prev and have.next and have.last) then return out end      -- not a game with steps: keep its row
    if st.strip == "dgs" then
        -- Dragon Go Server: start, back one move, replay the last 5, the flag (pass), chat, forward one, latest (no Refresh)
        local row = {}
        local function add(btn) if btn then row[#row + 1] = btn end end
        add(have.first); add(have.prev); add(have.replay5)
        add(have.flag or have.pass or { id = "flag", label = "Pass or resign", enabled = false })
        add(have.tryout); add(have.chat); add(have.next); add(have.last)
        local rows = { row }
        for i = 2, #b.rows do rows[#rows + 1] = b.rows[i] end
        out.bottom = { kind = "buttons", rows = rows }
        out.more = {}
        return out
    end
    local row, more, taken = {}, {}, {}
    local can_back, can_fwd = have.prev.enabled ~= false, have.next.enabled ~= false
    local function put(id)
        local btn = have[id]
        if not btn and id == "back10" then btn = { id = "back10", label = "-10", enabled = can_back } end
        if not btn and id == "ahead10" then btn = { id = "ahead10", label = "+10", enabled = can_fwd } end
        if btn then row[#row + 1] = btn; taken[btn.id] = true end
    end
    for _, id in ipairs(NAV) do put(id) end
    for _, btn in ipairs(first) do
        if not taken[btn.id] then
            if MORE_ID[btn.id] then more[#more + 1] = { id = btn.id, label = MORE_NAME[btn.id] or btn.label }
            else row[#row + 1] = btn end
        end
    end
    if #more > 0 then row[#row + 1] = { id = "__more", label = "More" } end
    local rows = { row }
    for i = 2, #b.rows do rows[#rows + 1] = b.rows[i] end
    out.bottom = { kind = "buttons", rows = rows }
    out.more = more
    return out
end

-- The controller's state, in the form this reader's layout draws
function GameScreen:_state()
    local st = self.controller:state()
    if DeviceProfile.large() then
        st = GameScreen.with_strip(st)
        st.large_strip = true
    end
    return st
end

-- Which layout this reader uses: the Elipsa's own, or the (frozen) original
function GameScreen:_make_layout(st)
    if DeviceProfile.large() then return GameScreen.layout_large(self.sw, self.sh, st, Kit.mm) end
    return GameScreen.layout(self.sw, self.sh, st, Kit.dp)
end

-- How long things take is logged (only the slow ones), so a sluggish screen can be diagnosed from the log
local function note_slow(what, started, limit)
    local ms = (os.clock() - started) * 1000
    if ms >= (limit or 150) then
        local ok, logger = pcall(require, "logger")
        if ok and logger then logger.info(string.format("GOReader: %s took %d ms", what, math.floor(ms))) end
    end
    return ms
end

function GameScreen:init()
    self.sw, self.sh = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.sw, h = self.sh }
    self.ges_events = { Tap = { GestureRange:new{ ges = "tap", range = self.dimen } } }
    self.key_events = {
        Back = { { "Back" } },
        Next = { { { "RPgFwd", "LPgFwd", "Right" } }, event = "NavKey", args = "next" },
        Prev = { { { "RPgBack", "LPgBack", "Left" } }, event = "NavKey", args = "prev" },
    }
    self._rects = {}
    self:update(true)
    self:_schedule_tick()
end

-- A stable text form of a value, to see whether something changed between two states
local function ser(v)
    local t = type(v)
    if t ~= "table" then return tostring(v) end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "=" .. ser(v[k]) end
    return "{" .. table.concat(out, ",") .. "}"
end

--[[ What part of the screen differs between two drawn states: a list of { x, y, w, h }
     (empty when nothing visible changed), or nil when the layout changed and the whole
     screen should be refreshed. Used for moves: only the points that changed on the
     board (the new stone, captures, the move marker), the bars and the text that
     changed are refreshed, not the whole screen. ]]
function GameScreen.changed_regions(prev, st, old_lay, lay)
    if not (prev and st and old_lay and lay and prev.board and st.board) then return nil end
    local a, b, ob, nb = prev.board, st.board, old_lay.board, lay.board
    if a.size ~= b.size or ob.x ~= nb.x or ob.y ~= nb.y or ob.w ~= nb.w or ob.h ~= nb.h then return nil end
    if (prev.bottom or {}).kind ~= (st.bottom or {}).kind or #((prev.bottom or {}).rows or {}) ~= #((st.bottom or {}).rows or {}) then return nil end
    local out = {}
    local function add(x, y, w, h) out[#out + 1] = { x = math.floor(x), y = math.floor(y), w = math.ceil(w), h = math.ceil(h) } end

    -- the board
    local size = b.size
    local minc, minr, maxc, maxr
    local function touch(c, r)
        if not c then return end
        minc = minc and math.min(minc, c) or c; maxc = maxc and math.max(maxc, c) or c
        minr = minr and math.min(minr, r) or r; maxr = maxr and math.max(maxr, r) or r
    end
    for r = 1, size do
        local ra, rb = a.board[r] or {}, b.board[r] or {}
        for c = 1, size do
            if (ra[c] or false) ~= (rb[c] or false) then touch(c, r) end
        end
    end
    if ser(a.last) ~= ser(b.last) then
        if a.last and a.last.col then touch(a.last.col, a.last.row) end
        if b.last and b.last.col then touch(b.last.col, b.last.row) end
    end
    local overlays = function(x) return ser({ x.marks, x.variations, x.candidates, x.dead, x.territory, x.focus, x.pending, x.cross }) end
    if overlays(a) ~= overlays(b) then
        add(nb.x, nb.y, nb.w, nb.h)                                   -- letters, counting marks: the whole board
    elseif minc then
        local cell = nb.lay.cell
        local x1, y1 = BoardView.px(nb.lay, minc, minr)
        local x2, y2 = BoardView.px(nb.lay, maxc, maxr)
        local m = math.ceil(cell * 0.75)
        local left, top = math.max(nb.x, nb.x + x1 - m), math.max(nb.y, nb.y + y1 - m)
        local right, bottom = math.min(nb.x + nb.w, nb.x + x2 + m), math.min(nb.y + nb.h, nb.y + y2 + m)
        add(left, top, right - left, bottom - top)
    end

    -- the bars and the text
    if lay.timeline and ser(prev.timeline) ~= ser(st.timeline) then add(lay.timeline.x, lay.timeline.y, lay.timeline.w, lay.timeline.h) end
    if prev.title ~= st.title or prev.counter ~= st.counter or ser(prev.strip) ~= ser(st.strip) then add(lay.header.x, lay.header.y, lay.header.w, lay.header.h) end
    if ser({ prev.black, prev.white, prev.to_move }) ~= ser({ st.black, st.white, st.to_move }) then
        add(lay.players.x, lay.players.y, lay.players.w, lay.players.h)
    end
    if prev.status ~= st.status or prev.busy ~= st.busy then
        local r = lay.status or (lay.confirm and lay.confirm.prompt)
        if r then add(r.x, r.y, r.w, r.h) end
    end
    if prev.comment ~= st.comment or ser(prev.chat_lines) ~= ser(st.chat_lines) then
        add(lay.comment.x, lay.comment.y, lay.comment.w, lay.comment.h)
    end
    if ser(prev.bottom) ~= ser(st.bottom) then
        if lay.confirm then add(lay.confirm.x, lay.confirm.y, lay.confirm.w, lay.confirm.h) end
        add(0, lay.rows.band_y, lay.sw, lay.sh - lay.rows.band_y)
    end
    return out
end

function GameScreen:update(no_refresh, mode)
    local t0 = os.clock()
    local prev_st, prev_lay = self.st, self.lay
    self.st = self:_state()
    self.lay = self:_make_layout(self.st)
    note_slow("preparing the screen (state)", t0, 100)
    if not no_refresh then
        -- a controller may ask for a full (flashing, clean) refresh for what just happened
        local wanted = self.controller.take_refresh_mode and self.controller:take_refresh_mode()
        local ok, logger = pcall(require, "logger")
        if mode or wanted == "full" or not self.controller.region_refresh then
            local use = mode or wanted or "ui"
            if ok and logger and use == "full" then logger.info("GOReader: full refresh requested") end
            UIManager:setDirty(self, use)
        else
            -- partial refresh of just what changed
            local regions = GameScreen.changed_regions(prev_st, self.st, prev_lay, self.lay)
            if regions == nil then
                UIManager:setDirty(self, "ui")
            else
                for _, r in ipairs(regions) do UIManager:setDirty(self, "ui", Geom:new{ x = r.x, y = r.y, w = r.w, h = r.h }) end
            end
        end
    end
end

function GameScreen:_schedule_tick()
    if not self.controller.tick then return end
    self._tick = self._tick or function()
        if self.closed then return end
        local now = os.time()
        local t0 = os.clock()
        local changed = self.controller:tick(now)
        note_slow("connection pump and tick", t0, 300)
        if changed then self:update(); self._clock_at = now
        else self:_refresh_clocks(now) end
        UIManager:scheduleIn(self.tick_seconds, self._tick)
    end
    UIManager:scheduleIn(self.tick_seconds, self._tick)
end

-- Live clocks: redraw just the player bar, and only when a clock reading changed
function GameScreen:_refresh_clocks(now)
    if not self.controller.live_clocks then return end
    if self._clock_at and now - self._clock_at < self.clock_seconds then return end
    self._clock_at = now
    local st = self:_state()
    local function sig(s) return ((s.black or {}).clock or "") .. "|" .. ((s.white or {}).clock or "") end
    if sig(st) == sig(self.st) then return end
    self.st = st
    local p = self.lay.players
    UIManager:setDirty(self, "ui", Geom:new{ x = p.x, y = p.y, w = p.w, h = p.h })
end

function GameScreen:getSize() return self.dimen end

-- -- painting ----------------------------------------------------------------

local function stone_icon(bb, cx, cy, r, color)
    bb:paintCircle(cx, cy, r, Kit.BLACK)
    if color == "W" then bb:paintCircle(cx, cy, r - 3, Kit.WHITE) end
end

function GameScreen:_paint_header(bb, x, y, st, h)
    if st.large_strip then return self:_paint_strip(bb, x, y, st) end
    local px = math.floor(h * 0.42)
    self._rects.back = { x = x, y = y, w = h * 1.6, h = h }
    Kit.text_left(bb, x + Kit.dp(12), y + h / 2, "‹ Back", px, Kit.BLACK, true)
    local counter = st.counter or ""
    local cw = Kit.text_width(bb, counter, px, true)
    Kit.text_right(bb, x + self.sw - Kit.dp(12), y + h / 2, counter, px, Kit.BLACK, true)
    local left = x + h * 1.6
    local avail = self.sw - h * 1.6 - cw - Kit.dp(28)
    Kit.text_centered(bb, left + avail / 2, y + h / 2, Kit.fit(bb, st.title or "", px, avail, true), px, Kit.BLACK, true)
    Kit.fill(bb, x, y + h - 2, self.sw, 2, Kit.BLACK)
    self._rects.menu = nil
end

-- The Elipsa's icon strip: Back, Home, the title, the move counter between the step buttons, and the Go-to menu
function GameScreen:_paint_strip(bb, x, y, st)
    local icons = {}
    if st.counter and st.counter ~= "" then icons[1] = { label = st.counter } end
    for _, it in ipairs(Topbar.section_icons(self) or {}) do icons[#icons + 1] = it end
    self._rects.strip = Topbar.paint(bb, x, y, self.sw, { title = st.title, back = true, home = true, goto_menu = true, icons = icons })
    self._rects.back, self._rects.menu = nil, nil
end

-- The dots of the game, with the move you are on ringed; tap one to go there
function GameScreen:_paint_timeline(bb, x, y, st, tl)
    local rect = self.lay.timeline
    local total, current = tl.total, tl.current
    local n = math.min(total + 1, 31)
    local start = math.max(0, math.min(current - 15, total - (n - 1)))
    local left, right = x + rect.x + Kit.mm(3), x + rect.x + rect.w - Kit.mm(3)
    local cy = y + rect.y + rect.h / 2
    local step = (n > 1) and (right - left) / (n - 1) or 0
    for i = 0, n - 1 do
        local move = start + i
        local cx = math.floor(left + i * step)
        if move == current then
            bb:paintCircle(cx, math.floor(cy), Kit.mm(2.2), Kit.BLACK)
            bb:paintCircle(cx, math.floor(cy), Kit.mm(1.3), Kit.WHITE)
            bb:paintCircle(cx, math.floor(cy), Kit.mm(0.7), Kit.BLACK)
        else
            bb:paintCircle(cx, math.floor(cy), Kit.mm(0.8), move < current and Kit.BLACK or Kit.MID)
        end
    end
    self._rects.timeline = { x = x + rect.x, y = y + rect.y, w = rect.w, h = rect.h, left = left, step = step, start = start, n = n }
end

function GameScreen:_paint_player(bb, x, y, w, h, p, color, active, fill)
    local px = math.floor(h * (self.lay and self.lay.large and 0.5 or 0.38))
    local ink = Kit.BLACK
    if fill and active then                      -- the side to move is shown as a solid block
        Kit.fill(bb, x, y, w, h, Kit.BLACK)
        ink = Kit.WHITE
        bb:paintCircle(math.floor(x + h * 0.45), math.floor(y + h / 2), math.floor(h * 0.26), Kit.WHITE)
        if color == "B" then bb:paintCircle(math.floor(x + h * 0.45), math.floor(y + h / 2), math.floor(h * 0.26) - 3, Kit.BLACK) end
    else
        stone_icon(bb, x + h * 0.45, y + h / 2, math.floor(h * 0.26), color)
    end
    local name = (p and p.name or "") .. ((p and p.rank and p.rank ~= "") and (" (" .. p.rank .. ")") or "")
    local clock = p and p.clock and p.clock ~= "" and p.clock or nil
    local right = x + w - Kit.dp(8)
    local extra = ""
    if p and p.captures and p.captures > 0 then extra = "  ×" .. p.captures end
    if clock then
        Kit.text_right(bb, right, y + h / 2, clock, px, ink, active)
        right = right - Kit.text_width(bb, clock, px, active) - Kit.dp(10)
    end
    Kit.text_left(bb, x + h * 0.85, y + h / 2, name .. extra, px, ink, active, right - (x + h * 0.85))
    if active and not fill then Kit.fill(bb, x + Kit.dp(4), y + h - 5, w - Kit.dp(8), 4, Kit.BLACK) end
end

function GameScreen:paintTo(bb, x, y)
    local t0 = os.clock()
    self:_paint(bb, x, y)
    note_slow("paint of " .. tostring(self.controller.title or "screen"), t0)
end

function GameScreen:_paint(bb, x, y)
    local st, lay = self.st, self.lay
    self._rects = { buttons = {}, confirm_buttons = {} }
    Kit.fill(bb, x, y, self.sw, self.sh, Kit.WHITE)

    self:_paint_header(bb, x, y + lay.header.y, st, lay.header.h)

    local half = math.floor(self.sw / 2)
    self:_paint_player(bb, x, y + lay.players.y, half, lay.players.h, st.black, "B", st.to_move == "B", st.turn_fill)
    self:_paint_player(bb, x + half, y + lay.players.y, half, lay.players.h, st.white, "W", st.to_move == "W", st.turn_fill)
    Kit.fill(bb, x, y + lay.players.y + lay.players.h - 1, self.sw, 1, Kit.LIGHT)

    BoardView.paint(bb, x + lay.board.x, y + lay.board.y, lay.board.lay, st.board, { show_numbers = st.show_numbers, sprites = true })

    if lay.timeline and st.timeline then self:_paint_timeline(bb, x, y, st, st.timeline) end

    if lay.confirm then
        local c = lay.confirm
        Kit.fill(bb, x + c.x, y + c.y, c.w, c.h, Kit.WHITE)
        Kit.border(bb, x + c.x, y + c.y, c.w, c.h, 4, Kit.BLACK)
        local bt = st.bottom
        local ppx = lay.large and Kit.mm(4.4) or math.floor(c.prompt.h * 0.46)
        Kit.text_centered(bb, x + c.prompt.x + c.prompt.w / 2, y + c.prompt.y + c.prompt.h / 2 + Kit.dp(4),
            Kit.fit(bb, bt.prompt or "", ppx, c.w - Kit.dp(24), true), ppx, Kit.BLACK, true)
        local buttons = bt.buttons
        if not buttons then
            buttons = { { "cancel", bt.cancel or "Cancel", "normal" },
                        { "confirm", bt.ok or "CONFIRM MOVE", st.busy and "disabled" or "primary" } }
        else
            local b2 = {}
            for _, b in ipairs(buttons) do b2[#b2 + 1] = { b.id, b.label, st.busy and "disabled" or b.style or "normal" } end
            buttons = b2
        end
        local rects
        if lay.large then       -- the Elipsa: a cross, a check mark, a check mark with an arrow
            rects = Topbar.icon_row(bb, x + c.buttons.x + Kit.dp(8), y + c.buttons.y, c.buttons.w - Kit.dp(16), c.buttons.h, buttons, Topbar.CONFIRM_ICON)
        else
            rects = Kit.button_row(bb, x + c.buttons.x + Kit.dp(8), y + c.buttons.y, c.buttons.w - Kit.dp(16), c.buttons.h - Kit.dp(8), buttons, Kit.dp(12))
        end
        self._rects.confirm_buttons = rects
    else
        local s = lay.status
        if st.status and st.status ~= "" then
            Kit.text_left(bb, x + s.x, y + s.y + s.h / 2, st.status, math.floor(s.h * 0.6), Kit.BLACK, true, s.w)
        end
    end

    -- comment text (on the Elipsa the last chat messages of the game, newest last, directly above the buttons)
    local cm = lay.comment
    local text, at_bottom = st.comment, st.comment_bottom
    if lay.large and st.chat_lines and #st.chat_lines > 0 then text, at_bottom = table.concat(st.chat_lines, "\n"), true end
    local px = cm.px or math.floor(Kit.dp(18))
    if cm.h > (lay.large and math.floor(px * 1.3) or Kit.dp(30)) and text and text ~= "" then
        local lines = Kit.wrap(bb, text, px, cm.w)
        local line_h = math.floor(px * 1.3)
        local max_lines = math.floor(cm.h / line_h)
        if at_bottom then
            -- newest line last, sitting directly above the buttons
            local first = math.max(1, #lines - max_lines + 1)
            local shown = #lines - first + 1
            local top = cm.y + cm.h - shown * line_h
            for i = first, #lines do
                local text = lines[i]
                if i == first and first > 1 then text = Kit.fit(bb, "… " .. text, px, cm.w) end
                Kit.text_left(bb, x + cm.x, y + top + (i - first + 0.5) * line_h, text, px, Kit.DARK)
            end
        else
            for i = 1, math.min(#lines, max_lines) do
                local text = lines[i]
                if i == max_lines and #lines > max_lines then text = Kit.fit(bb, text .. " …", px, cm.w) end
                Kit.text_left(bb, x + cm.x, y + cm.y + (i - 0.5) * line_h, text, px, Kit.DARK)
            end
        end
        self._rects.comment = { x = x + cm.x, y = y + cm.y, w = cm.w, h = cm.h }
    end

    -- bottom button rows
    local bt = st.bottom
    if bt and bt.kind == "buttons" then
        local rl = lay.rows
        for i, row in ipairs(bt.rows) do
            local items = {}
            -- on the Elipsa the way out is also at the bottom, under the thumb (when the row has room for it)
            if lay.large and i == 1 and st.back_button and #row <= 8 then items[1] = { "__back", "‹ Back", "normal" } end
            for _, b in ipairs(row) do items[#items + 1] = { b.id, b.label, b.style or (b.enabled == false and "disabled") or "normal" } end
            local ry = y + rl.band_y + rl.gap + (i - 1) * (rl.h + rl.gap)
            local rects = lay.large and Topbar.icon_row(bb, x + rl.x, ry, rl.w, rl.h, items)
                or Kit.button_row(bb, x + rl.x, ry, rl.w, rl.h, items, Kit.dp(4))
            for _, r in ipairs(rects) do self._rects.buttons[#self._rects.buttons + 1] = r end
        end
    end

    if st.busy then
        Kit.text_right(bb, x + self.sw - Kit.dp(12), y + lay.players.y + lay.players.h + Kit.dp(14), "working…", Kit.dp(16), Kit.GRAY)
    end
end

-- -- input -------------------------------------------------------------------

function GameScreen:_mode_for(before, after)
    local b = before and before.bottom and before.bottom.kind
    local a = after and after.bottom and after.bottom.kind
    if a ~= b then return "partial" end              -- confirm shown/hidden: board fades or returns
    return "ui"
end

function GameScreen:_act(fn)
    local before = self.st
    fn()
    if self.closed then return end
    self.st = nil
    local after = self:_state()
    self.st, self.lay = after, self:_make_layout(after)
    UIManager:setDirty(self, self:_mode_for(before, after))
end

function GameScreen:onTap(_, ges)
    local p = ges.pos
    local st, lay = self.st, self.lay
    if st.busy then return true end

    local r = self._rects
    if r.timeline and p.y >= r.timeline.y and p.y < r.timeline.y + r.timeline.h and self.controller.goto_move then
        local t = r.timeline
        local i = (t.step > 0) and math.floor((p.x - t.left) / t.step + 0.5) or 0
        i = math.max(0, math.min(t.n - 1, i))
        self:_act(function() self.controller:goto_move(t.start + i) end)
        return true
    end
    if r.strip then
        for _, b in ipairs(r.strip) do
            if p.x >= b.x and p.x < b.x + b.w and p.y >= b.y and p.y < b.y + b.h then
                if b.enabled == false then return true end
                if b.id == "back" then return self:do_back()
                elseif b.id == "home" then local home = self.home_action or Topbar.hooks.home; if home then self:_leave(home) end
                elseif b.id == "goto" then Topbar.goto_menu(function(fn) self:_leave(fn) end, self.section)
                elseif b.id == "wifi" then Topbar.tap_wifi(self)
                else self:_act(function() self.controller:button(b.id) end) end
                return true
            end
        end
    end
    if r.back and p.y < r.back.y + r.back.h and p.x < r.back.x + r.back.w then
        return self:do_back()
    end
    if st.bottom and st.bottom.kind == "confirm" then
        local hit = Kit.hit(r.confirm_buttons, p.x, p.y)
        if hit then
            if hit.enabled ~= false then self:_act(function() self.controller:button(hit.id) end) end
            return true
        end
        -- while confirming only the board answers (to choose another point)
        if p.y >= lay.board.y and p.y < lay.board.y + lay.board.h then return self:_board_tap(p) end
        return true
    end
    local b = Kit.hit(r.buttons, p.x, p.y)
    if b then
        if b.id == "__back" then return self:do_back() end
        if b.id == "__more" then self:_more(); return true end
        if b.enabled then self:_act(function() self.controller:button(b.id) end) end
        return true
    end
    if p.y >= lay.board.y and p.y < lay.board.y + lay.board.h then return self:_board_tap(p) end
    if r.comment and p.y >= r.comment.y and p.y < r.comment.y + r.comment.h then
        if lay.large and st.chat_lines and #st.chat_lines > 0 then self:_act(function() self.controller:button("chat") end); return true end
        if self.controller.show_comment then self.controller:show_comment(); return true end
    end
    return true
end

-- The More icon: what did not fit in the row of icons
function GameScreen:_more()
    local choices = {}
    for i, m in ipairs(self.st.more or {}) do choices[i] = { m.id, m.label } end
    if #choices == 0 then return end
    require("goreader.app.env").choice_dialog("More", choices, function(id)
        if id and not self.closed then self:_act(function() self.controller:button(id) end) end
    end)
end

function GameScreen:_board_tap(p)
    local lay = self.lay
    local col, row = BoardView.point_at(lay.board.lay, p.x - lay.board.x, p.y - lay.board.y)
    if col then self:_act(function() self.controller:board_tap(col, row) end) end
    return true
end

-- Home and the Go-to menu: close this screen the way Back does (so its tidying-up runs), drop whatever that put
-- up in its place (the list the game came from), then run fn
function GameScreen:_leave(fn)
    Topbar.leave(self, fn, function() if self.controller.back then return self.controller:back() end end)
end

function GameScreen:do_back()
    local close = true
    if self.controller.back then close = self.controller:back() end
    if close ~= false then self:close() else self:update() end
    return true
end

function GameScreen:onBack() return self:do_back() end

function GameScreen:onNavKey(dir)
    if self.st and self.st.bottom and self.st.bottom.kind == "confirm" then return true end
    self:_act(function() self.controller:button(dir) end)
    return true
end

function GameScreen:close()
    if self.closed then return end
    self.closed = true
    UIManager:close(self)
    UIManager:setDirty("all", "full")
    if self.on_close then Kit.safe(self.on_close) end
end

Topbar.network_handlers(GameScreen)

return GameScreen

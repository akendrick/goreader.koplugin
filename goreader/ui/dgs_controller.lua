--[[
    goreader/ui/dgs_controller.lua - drives a GameScreen for one DGS game.

        local c = DGSController.new{
            game = DGSGame,
            submit = function(payload) -> true | nil, err,       -- sends the move
            refresh = function() -> { sgf, move_id, my_color } | nil, err,
            schedule = function(fn),      -- run fn after the screen showed "working"
            notify = function(text),      -- a pop-up message (optional)
            go_next = function() -> true, -- (optional) closes this game and opens the next one waiting for you;
                                          -- when given, the last confirmation offers SUBMIT & VIEW and SUBMIT & NEXT GAME
            cross_lines = bool,           -- (optional) mark the chosen point with bold lines instead of dimming the board
        }
        GameScreen:new{ controller = c }       -- c.on_change is set by the screen

    Moves are always staged first and sent only from the CONFIRM MOVE button.
--]]

local DGSGame = require("goreader.core.dgsgame")
local Last    = require("goreader.ui.lastmove")

local Controller = {}
Controller.__index = Controller

local REASONS = {
    occupied = "That point is already taken.",
    suicide = "Not allowed: that move has no liberties.",
    ko = "Not allowed: ko. Play elsewhere first.",
    superko = "Not allowed: that repeats an earlier position.",
    not_your_turn = "It is not your turn.",
    not_latest = "Go to the last move first.",
    submitting = "Still sending the last move.",
}

function Controller.new(opts)
    return setmetatable({
        game = assert(opts.game), submit = opts.submit, refresh = opts.refresh,
        schedule = opts.schedule or function(fn) fn() end, notify = opts.notify or function() end,
        play_out = opts.play_out,          -- function(controller): opens the play-out board
        go_next = opts.go_next, cross_lines = opts.cross_lines,
        tried = opts.tried,                -- function(game) -> the lines already tried here, counted on the Play out button
        resign = opts.resign,              -- function({gid, move_id}) -> true | nil, why: resign the game on the server
        choose = opts.choose,              -- function(title, { {id, label}, ... }, cb(id)): a few choices on screen
        after = opts.after,                -- function(seconds, fn): run fn later (the replay of the last moves steps on by itself)
        chat = opts.chat,                  -- function(): the message window (a Chat button is shown when given)
        pending_message = opts.pending_message,   -- function() -> text waiting to go with the next move, or nil
        phase = nil,                       -- nil | "options" (CANCEL / PLAY OUT / SUBMIT) | "confirm"
        busy = false, on_change = function() end,
    }, Controller)
end

local function changed(self) self.on_change() end

-- ---------------------------------------------------------------------------
-- What the screen shows
-- ---------------------------------------------------------------------------

function Controller:state()
    local g = self.game
    if not g:staged() then self.phase = nil end
    local board, s = g:board_state(self.phase == "confirm" and "confirm" or "options", self.cross_lines)
    local st = {
        title = (g.opponent and (g.opponent .. "  ·  ") or "") .. s.size .. "x" .. s.size,
        counter = s.move_number .. " / " .. s.total,
        black = { name = s.black.name, rank = s.black.rank, captures = s.captures.B },
        white = { name = s.white.name, rank = s.white.rank, captures = s.captures.W },
        to_move = (not g:finished()) and g:next_color() or nil,
        board = board, status = g:status_line(),
        comment = (g:staged() and "") or ((s.comment ~= "" and s.comment) or s.analysis_note or ""),
        busy = self.busy, back_button = self.cross_lines,         -- the Elipsa's DGS screens: a Back button at the bottom
        strip = "dgs",                                            -- the Elipsa's row of icons for this game (GameScreen.with_strip)
    }
    -- the last messages of the game, for screens with room to show them under the board (the Elipsa's)
    local chat = g:chat_lines(6)
    if #chat > 0 then st.chat_lines = chat end
    -- always say where the latest move is: the current move is what you came to see
    local lm = Last.text(s.last, s.size, s.move_number)
    if lm and not g:staged() and not (g.message and g.message ~= "") then
        st.status = st.status .. "  ·  last: " .. lm
    end
    if g:staged() then
        local what = g:describe_staged()
        if self.phase == "confirm" then
            local with = self.pending_message and self.pending_message()
            st.bottom = { kind = "confirm", prompt = "Submit " .. what .. (with and " (with your message)" or "") .. " to Dragon Go Server?",
                          buttons = { { id = "cancel", label = "Cancel" }, { id = "confirm", label = "CONFIRM MOVE", style = "primary" } } }
            if self.go_next then                          -- after sending: look at the game, or go straight on to the next one
                st.bottom.buttons = { { id = "cancel", label = "Cancel" },
                                      { id = "confirm", label = "SUBMIT & VIEW", style = "primary" },
                                      { id = "confirm_next", label = "SUBMIT & NEXT", style = "primary" } }
            end
        else
            st.bottom = { kind = "confirm", prompt = what .. ": what next?",
                          buttons = { { id = "cancel", label = "CANCEL" }, { id = "playout", label = "PLAY OUT" },
                                      { id = "submit", label = "SUBMIT", style = "primary" } } }
        end
    else
        -- one small row: navigation, then actions
        local row = {
            { id = "first", label = "|<", enabled = s.can_prev }, { id = "prev", label = "<", enabled = s.can_prev },
            { id = "next", label = ">", enabled = s.can_next }, { id = "last", label = ">|", enabled = s.can_next },
        }
        if self.cross_lines then row[#row + 1] = { id = "replay5", label = "Replay 5", enabled = s.move_number > 0 } end     -- the Elipsa's
        if self.cross_lines then
            -- the Elipsa's flag: Pass or Resign, a choice (resigning is possible on the opponent's turn too)
            row[#row + 1] = { id = "flag", label = "Pass or resign", enabled = not g:finished() }
        elseif g:can_move() then row[#row + 1] = { id = "pass", label = "Pass" } end
        -- the Elipsa's way into Play it out. The lines tried are shown only there: the game opens as the plain position
        if self.cross_lines and self.play_out and g:can_move() then
            local n = #(self.tried and self.tried(g) or {})
            row[#row + 1] = { id = "tryout", label = n > 0 and ("Play out (" .. n .. ")") or "Play out" }
        end
        if self.chat then row[#row + 1] = { id = "chat", label = "Chat" } end
        row[#row + 1] = { id = "reload", label = "Refresh" }
        st.bottom = { kind = "buttons", rows = { row } }
    end
    return st
end

-- ---------------------------------------------------------------------------
-- Input
-- ---------------------------------------------------------------------------

function Controller:board_tap(col, row)
    if self.busy then return end
    local g = self.game
    g.message = nil
    if g:my_turn() then
        local ok, why = g:stage(col, row)
        if not ok then g.message = REASONS[why] or ("Cannot play there (" .. tostring(why) .. ")")
        else self.phase = "options" end                  -- a new point: back to the three choices
    end
end

function Controller:_do_submit()
    local g = self.game
    local want_next = self.after_submit == "next"
    self.after_submit = nil
    local payload = g:confirm_payload()
    local ok, err = self.submit(payload)
    if not ok then
        g:submit_failed(err)
    else
        self.phase = nil
        local fresh = self.refresh and self.refresh()
        g:submitted(fresh and fresh.sgf or nil)
        if fresh and fresh.move_id then g.move_id = fresh.move_id end
        -- Safety net: the server's record must show the move we chose. DGS's move
        -- label format is not yet proven on the device, so say so loudly if it differs.
        if fresh and fresh.sgf then
            local last = g.model:state().last
            if last and not payload.col and not last.pass then
                g.message = "WARNING: you passed but the server shows a stone at the last move. Check the game."
            elseif last and payload.col and (last.col ~= payload.col or last.row ~= payload.row) then
                g.message = "WARNING: the server recorded a different move than the one you chose. Check the game."
            end
        end
    end
    self.busy = false
    if want_next and self.go_next and g.sent then
        -- never move on past a warning: the player has to look at the game
        if (g.message or ""):find("^WARNING") then return changed(self) end
        if self.go_next() then return end
        g.message = "Move sent. No other game is waiting for you."
    end
    changed(self)
end

function Controller:_do_refresh()
    local g = self.game
    local fresh, err = self.refresh and self.refresh()
    if fresh and fresh.sgf then
        local ng = DGSGame.new{ sgf = fresh.sgf, my_color = fresh.my_color or g.my_color, gid = g.gid,
                                move_id = fresh.move_id or g.move_id, opponent = g.opponent }
        if ng then
            self.game = ng
            ng.message = "Updated."
        else
            g.message = "Could not read the updated game."
        end
    else
        g.message = "Could not refresh (" .. tostring(err or "no connection") .. ")"
    end
    self.busy = false
    changed(self)
end

-- A tap on the dots under the board
function Controller:goto_move(n) self.game.message = nil; self.game.model:goto_move(n) end

-- Replay the last 5 moves: back 5 moves from where the game is shown, then forward a move at a time (every
-- REPLAY_SECONDS, drawn once per move) to where it was. Any other button stops it where it is.
Controller.REPLAY_SECONDS = 1.5
Controller.REPLAY_MOVES = 5

function Controller:start_replay()
    local g = self.game
    local m = g.model
    local at = self.replay and self.replay.to or m:state().move_number         -- pressed again: from the start again
    if at == 0 then g.message = "There are no moves to replay yet."; return end
    local from = math.max(0, at - Controller.REPLAY_MOVES)
    self.replay_id = (self.replay_id or 0) + 1
    self.replay = { to = at, id = self.replay_id }
    m:goto_move(from)
    g.message = string.format("Replay: move %d of %d", from, at)
    self:_schedule_replay()
end

function Controller:_schedule_replay()
    if not self.after then return end
    local id = self.replay_id
    self.after(Controller.REPLAY_SECONDS, function() self:replay_step(id) end)
end

-- One move on; the last one ends the replay at the move it began from. `id` ties a step to the replay that asked for it.
function Controller:replay_step(id)
    local r = self.replay
    if not r or (id and r.id ~= id) then return end
    local g = self.game
    local m = g.model
    m:next()
    local cur = m:state().move_number
    if cur >= r.to then
        self.replay = nil
        g.message = "Replay finished."
    else
        g.message = string.format("Replay: move %d of %d", cur, r.to)
        self:_schedule_replay()
    end
    changed(self)
end

-- The flag: Pass (when it is your move) or Resign, then a second question before a game is given up
function Controller:ask_flag()
    local g = self.game
    if g:finished() then g.message = "This game is over."; return end
    if not self.choose then g.message = "Choosing is not available here."; return end
    local choices = {}
    if g:can_move() then choices[#choices + 1] = { "pass", "Pass" } end
    choices[#choices + 1] = { "resign", "Resign the game…" }
    choices[#choices + 1] = { "cancel", "Cancel" }
    self.choose("Pass or resign", choices, function(c)
        if c == "pass" then self:button("pass"); changed(self)
        elseif c == "resign" then self:ask_resign() end
    end)
end

function Controller:ask_resign()
    local g = self.game
    self.choose("Resign the game" .. (g.opponent and (" against " .. g.opponent) or "") .. "?\nThis ends the game and cannot be undone.", {
        { "yes", "Yes, resign" }, { "no", "No, keep playing" } }, function(c)
        if c == "yes" then self:_start_resign() end
    end)
end

function Controller:_start_resign()
    local g = self.game
    if not self.resign then g.message = "Resigning is not available."; return changed(self) end
    if g:staged() then g:cancel(); self.phase = nil end
    self.busy = true
    g.message = "Resigning…"
    changed(self)
    self.schedule(function() self:_do_resign() end)
end

function Controller:_do_resign()
    local g = self.game
    local ok, err = self.resign{ gid = g.gid, move_id = g.move_id }
    if not ok then
        g.message = "Not resigned: " .. tostring(err)
        self.busy = false
        return changed(self)
    end
    -- the game as the server has it now: it is over
    local fresh = self.refresh and self.refresh()
    local ng = fresh and fresh.sgf and DGSGame.new{ sgf = fresh.sgf, my_color = fresh.my_color or g.my_color, gid = g.gid,
                                                    move_id = fresh.move_id or g.move_id, opponent = g.opponent }
    if ng then self.game = ng; g = ng end
    g.message = "You resigned. The game is over."
    g.resigned = true
    self.busy = false
    changed(self)
end

function Controller:button(id)
    local g = self.game
    if self.busy then return end
    local m = g.model
    if id ~= "replay5" and self.replay then self.replay = nil end        -- anything else pressed: the replay stops here
    if id == "replay5" then self:start_replay()
    elseif id == "flag" then self:ask_flag()
    elseif id == "first" then m:first(); g.message = nil
    elseif id == "prev" then m:prev(); g.message = nil
    elseif id == "next" then m:next(); g.message = nil
    elseif id == "last" then m:last(); g.message = nil
    elseif id == "back10" then m:prev(10); g.message = nil
    elseif id == "ahead10" then m:next(10); g.message = nil
    elseif id == "cancel" then
        if self.phase == "confirm" then self.phase = "options"      -- one step back: the three choices
        else g:cancel(); self.phase = nil end                        -- CANCEL: back to the last move
    elseif id == "submit" then
        if g:staged() then self.phase = "confirm" end
    elseif id == "playout" then
        if g:staged() and self.play_out then self.play_out(self) end
    elseif id == "tryout" then
        g.message = nil
        if g:can_move() and self.play_out then self.play_out(self) end
    elseif id == "pass" then
        local ok, why = g:stage_pass()
        if not ok then g.message = REASONS[why] or "Cannot pass now." else self.phase = "options" end
    elseif id == "confirm" or id == "confirm_next" then
        if not g:begin_submit() then return end
        self.after_submit = (id == "confirm_next") and "next" or nil
        self.busy = true
        self.schedule(function() self:_do_submit() end)
    elseif id == "chat" then
        if self.chat then self.chat() end
    elseif id == "reload" then
        self.busy = true
        g.message = "Refreshing…"
        self.schedule(function() self:_do_refresh() end)
    end
end

-- Back button: step back out of the move choices first; leave only when nothing is pending
function Controller:back()
    if self.game:staged() then
        if self.phase == "confirm" then self.phase = "options"
        else self.game:cancel(); self.phase = nil end
        return false
    end
    return true
end

function Controller:show_comment() end

return Controller

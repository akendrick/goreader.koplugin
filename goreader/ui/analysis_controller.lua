--[[
    goreader/ui/analysis_controller.lua - reviewing a game an engine has analysed, laid out as AI Sensei does it:
    the move about to be played, what it cost in points, who is ahead, a graph of the whole game with the major
    errors on it, and better moves (A, B, C) only where the game move was a major error.

    Play-out, notes, marks, branch names and the tree are the review controller's. No drawing here.
--]]

local Review   = require("goreader.ui.review_controller")
local Model    = require("goreader.ui.gamemodel")
local Analysis = require("goreader.core.analysis")
local SGF      = require("goreader.core.sgf")

local Controller = setmetatable({}, { __index = Review })
Controller.__index = Controller

Controller.CHOICES = 3          -- alternatives shown at an error
Controller.CLOSE = 3            -- ... each within this many points of the best

function Controller.new(opts)
    local self = Review.new(opts)
    setmetatable(self, Controller)
    self.sensei = Analysis.sensei(self.model.game)          -- AI Sensei's own review, when the file has one
    self.more_menu = opts.more_menu                         -- function(choices, cb(id))
    local errors = self:errors()
    if errors[1] then self.model.game.current = errors[1].node.parent end      -- start where it first went wrong
    return self
end

-- The major errors of the game as played (its main line)
function Controller:errors()
    if self.sensei then return self.sensei.errors end
    return Analysis.errors(self.model:reviews())
end

-- The game move that comes next, or nil at the end of a line. A reader's own move is never "the game's".
function Controller:_next()
    local node = self.model.game.current
    local child = node.children[1]
    if not child or (child.props[Model.PLAYED] and self.model:on_main_line()) then return nil end
    return child
end

function Controller:_error_for(node)
    for _, e in ipairs(self:errors()) do
        if e.node == node then return e end
    end
end

-- Better moves than the one about to be played, only when that one is a major error
function Controller:choices()
    local child = self:_next()
    if not child or not self:_error_for(child) then return {} end
    local game = self.model.game
    if self.sensei then
        local theirs = Analysis.sensei_choices(game, game.current)
        for i, c in ipairs(theirs) do c.label = ("ABCDE"):sub(i, i) end
        return theirs
    end
    local info = Analysis.get(game.current, game.board_size)
    if not info then return {} end
    local color, coord = child:move()
    local played = coord and SGF.sgf_to_coord(coord, game.board_size)
    local sign = color == "B" and 1 or -1
    local best, out = nil, {}
    for _, c in ipairs(info.candidates) do
        local same = played and c.col == played.col and c.row == played.row
        local worth = c.score and c.score * sign
        if c.col and not same then
            best = best or worth
            if (not best or not worth or worth >= best - Controller.CLOSE) and #out < Controller.CHOICES then
                out[#out + 1] = { label = ("ABC"):sub(#out + 1, #out + 1), col = c.col, row = c.row, pv = c.pv, score = c.score }
            end
        end
    end
    return out
end

-- Follow one of the better moves, laying out the engine's continuation so it can be stepped through
function Controller:follow(choice)
    local m = self.model
    if choice.node then m.game.current = choice.node; return end          -- the line is already in the file
    local line = choice.pv and #choice.pv > 0 and choice.pv or { { col = choice.col, row = choice.row } }
    local first
    for i = 1, math.min(#line, 8) do
        if not line[i].col then break end
        local node = m:play_move(line[i].col, line[i].row)
        if not node then break end
        first = first or node
    end
    if first then m.game.current = first end
end

function Controller:goto_move(n)
    self.model.game:go_to_root()
    self.model:goto_move(n)
end

local function score_text(score)
    if not score then return nil end
    return string.format("%s+%.1f", score >= 0 and "B" or "W", math.abs(score))
end

-- What the reader wrote, without the lines an analysis added (ours or AI Sensei's)
local ADDED = { "^%a+: lost ", "^Engine suggestion", "^%a+!%s*$", "^This move is [%d%.]+ points worse",
                "^%a+ is ahead by [%d%.]+", "^I would play here", "^Dragon Go Server: " }
local function own_comment(text)
    local out = {}
    text = tostring(text or "")
    if text:match("^%s*Mistakes:") then return "" end                    -- AI Sensei's table on the first node
    for line in text:gmatch("[^\r\n]+") do
        local added = line:match("^%s*$") ~= nil
        for _, pattern in ipairs(ADDED) do added = added or line:match(pattern) ~= nil end
        if not added then out[#out + 1] = line end
    end
    return table.concat(out, " ")
end

function Controller:state()
    local m = self.model
    local game = m.game
    local s = m:state()
    local rows = {}
    for r = 1, s.size do
        rows[r] = {}
        for c = 1, s.size do rows[r][c] = s.board[r][c] or false end
    end
    local main = m:on_main_line()
    local choices = self:choices()
    local board = { size = s.size, board = rows, last = s.last, marks = s.marks, candidates = choices }
    board.tried = s.off_game                              -- stones of a variation are grey (this screen is the Elipsa's)

    local child = self:_next()
    local ahead
    if child then
        local color, coord = child:move()
        local c = coord and SGF.sgf_to_coord(coord, s.size)
        local err = self:_error_for(child)
        ahead = { score = err and err.score, number = s.move_number + 1, color = color, col = c and c.col, row = c and c.row, pass = not c,
                  error = err and err.kind or nil, loss = err and err.loss or nil }
    end

    local info = Analysis.get(game.current, s.size)
    local note = own_comment(s.comment)
    local words = {}
    if self.message then words[#words + 1] = self.message
    else
        if s.judgement then words[#words + 1] = s.judgement.symbol .. " " .. s.judgement.name end
        if s.branch ~= "" then words[#words + 1] = "[" .. s.branch .. "]" end
        if not main then words[#words + 1] = "Variation (Main goes back to the game)" end
        if self.playing then words[#words + 1] = (s.to_move == "B" and "Black" or "White") .. " to play" end
        if note ~= "" then words[#words + 1] = note end
        if not ahead and main and s.result ~= "" then words[#words + 1] = "Result: " .. s.result end
    end

    -- the graph: our engine's score move by move; AI Sensei's own wherever it states one
    local scores, total = {}, 0
    for _, p in ipairs(Analysis.series(game)) do
        if p.score then scores[p.move] = p.score end
    end
    for move, lead in pairs(self.sensei and self.sensei.scores or {}) do scores[move] = lead end
    local node = game.root
    while node and node.children[1] and not node.children[1].props[Model.PLAYED] do
        node = node.children[1]
        if node:move() then total = total + 1 end
    end

    local errors = self:errors()
    local here = m:main_line_move()
    local before, after = false, false
    for _, e in ipairs(errors) do
        if e.move - 1 < here then before = true end
        if e.move - 1 > here then after = true end
    end

    return {
        title = self.title or (s.black.name .. " vs " .. s.white.name),
        black = s.black, white = s.white, captures = s.captures,
        -- at an AI Sensei mistake, the score it states for that move
        board = board, ahead = ahead, score = (ahead and ahead.score) or (info and info.score) or scores[s.move_number],
        score_text = score_text((ahead and ahead.score) or (info and info.score) or scores[s.move_number]),
        text = table.concat(words, "  \194\183  "),
        graph = { scores = scores, total = total, cursor = here, errors = errors },
        -- one row, to leave the room to the board; the rest is under "More"
        rows = {
            { { id = "back", label = "‹ Back" }, { id = "first", label = "|<", enabled = s.can_prev },
              { id = "prev_error", label = "‹ Error", enabled = before }, { id = "prev", label = "<", enabled = s.can_prev },
              { id = "next", label = ">", enabled = s.can_next }, { id = "next_error", label = "Error ›", enabled = after },
              { id = "last", label = ">|", enabled = s.can_next },
              { id = "play", label = "Play", style = self.playing and "toggle_on" or "primary" },
              { id = "more", label = "More" } },
        },
    }
end

-- What the "More" pop-up offers here: only what can be done at this position
function Controller:more_choices()
    local m = self.model
    local s, main = m:state(), m:on_main_line()
    local out = { { "note", "Note on this move" } }
    if s.can_prev then out[#out + 1] = { "mark", "Mark this move" } end
    out[#out + 1] = { "tree", "Variation tree" }
    if not main then
        out[#out + 1] = { "mainline", "Back to the game" }
        out[#out + 1] = { "label", "Name this branch" }
    end
    if m:can_undo() then out[#out + 1] = { "undo", "Undo my last move" } end
    if self.playing then out[#out + 1] = { "pass", "Pass" } end
    return out
end

function Controller:board_tap(col, row)
    if not self.playing then
        self.message = nil
        for _, c in ipairs(self:choices()) do
            if c.col == col and c.row == row then return self:follow(c) end
        end
    end
    return Review.board_tap(self, col, row)
end

function Controller:button(id)
    if id == "more" then
        if self.more_menu then
            self.more_menu(self:more_choices(), function(choice)
                if choice then self:button(choice); self.on_change() end
            end)
        end
        return
    end
    if id == "prev_error" or id == "next_error" then
        self.message = nil
        local here, target = self.model:main_line_move(), nil
        for _, e in ipairs(self:errors()) do
            if id == "next_error" and e.move - 1 > here then target = e; break end
            if id == "prev_error" and e.move - 1 < here then target = e end
        end
        if target then self.model.game.current = target.node.parent end
        return
    end
    return Review.button(self, id)
end

return Controller

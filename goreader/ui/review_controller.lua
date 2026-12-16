--[[
    goreader/ui/review_controller.lua - drives a GameScreen to review an SGF
    game: step through moves and variations, see comments, engine annotations
    (winrate, suggested moves, mistakes) and add your own notes.

        local c = ReviewController.new{
            model = ReviewModel, title = "...",
            edit_note = function(initial, cb) end,   -- opens a text box; cb(text)
            save = function(sgf_text) -> true | nil, err,
            -- "Play it out": study moves on the same game tree (a second button row)
            play_out = bool,
            choose_mark = function(current_id | nil, cb) end,   -- cb(id | "none" | nil to cancel)
            ask_branch_name = function(initial, cb) end,        -- cb(text | nil)
            show_tree = function(model, on_done) end,
        }
--]]

local Last = require("goreader.ui.lastmove")

local Controller = {}
Controller.__index = Controller

local KIND_TEXT = { inaccuracy = "Inaccuracy", mistake = "Mistake", blunder = "Blunder" }

local REASONS = {
    occupied = "That point is taken.", suicide = "Not allowed: no liberties.",
    ko = "Not allowed: ko.", superko = "Not allowed: repeats a position.",
}

function Controller.new(opts)
    if opts.play_out then opts.model.mark_played = true end
    return setmetatable({
        play_out = opts.play_out, playing = false, choose_mark = opts.choose_mark,
        ask_branch_name = opts.ask_branch_name, show_tree = opts.show_tree,
        model = assert(opts.model), title = opts.title,
        edit_note = opts.edit_note or function() end, save = opts.save, chat = opts.chat, back_button = opts.back_button,
        try_moves = opts.try_moves,
        show_numbers = false, number_span = 10, message = nil,
        on_change = function() end,
    }, Controller)
end

-- Move numbers for the last few moves on the line to this position
function Controller:_numbers(size)
    local out = {}
    local g = self.model.game
    local path, n = {}, g.current
    while n do table.insert(path, 1, n); n = n.parent end
    local SGF = require("goreader.core.sgf")
    local count = 0
    for _, node in ipairs(path) do
        local color, coord = node:move()
        if color then
            count = count + 1
            local c = coord and SGF.sgf_to_coord(coord, size)
            if c then out[c.col .. "," .. c.row] = count end
        end
    end
    -- keep only the newest `number_span`
    local keep = {}
    for key, nn in pairs(out) do if nn > count - self.number_span then keep[key] = nn end end
    return keep
end

function Controller:state()
    local m = self.model
    local s = m:state()
    local rows = {}
    for r = 1, s.size do
        rows[r] = {}
        for c = 1, s.size do rows[r][c] = s.board[r][c] or false end
    end
    local board = { size = s.size, board = rows, last = s.last, marks = s.marks,
                    candidates = s.candidates, variations = s.variations }
    if require("goreader.app.device_profile").large() then      -- variations in grey
        board.tried = s.off_game
        for _, v in ipairs(board.variations or {}) do v.grey = v.off end
    end
    if self.show_numbers then board.numbers = self:_numbers(s.size) end

    -- status line: what the engine thought, and how the move just played rated
    local status = s.analysis and s.analysis.text or ""
    local pr = s.played_rating
    if pr and pr.kind then
        local loss = string.format("%d%%", math.floor(pr.loss_wr * 100 + 0.5))
        status = (KIND_TEXT[pr.kind] or pr.kind) .. " (-" .. loss .. ")" .. (status ~= "" and ("  ·  " .. status) or "")
    end
    if self.message then status = self.message
    elseif status == "" then
        status = s.main_line and "" or ("Variation " .. s.sibling .. "/" .. s.siblings)
        if status == "" and s.result ~= "" then status = "Result: " .. s.result end
    end

    local text = s.comment
    if s.analysis_note then text = (text ~= "" and (text .. "\n\n") or "") .. s.analysis_note end
    -- a branch's name is already on the status line
    if s.node_name ~= "" and not (self.play_out and s.node_name == s.branch) then text = s.node_name .. (text ~= "" and ("\n" .. text) or "") end

    -- one small row: navigation, then the tools
    local has_analysis = m:has_analysis()
    local row = {
        { id = "first", label = "|<", enabled = s.can_prev }, { id = "prev", label = "<", enabled = s.can_prev },
        { id = "next", label = ">", enabled = s.can_next }, { id = "last", label = ">|", enabled = s.can_next },
        { id = "ahead10", label = "+10", enabled = s.can_next },
    }
    if has_analysis then                       -- engine tools only when the file has engine notes
        row[#row + 1] = { id = "mistake", label = "Mistake" }
        row[#row + 1] = { id = "cands", label = "Hints", style = m.show_candidates and "toggle_on" or nil }
    end
    if self.play_out then                      -- "Main" and "Note" move to the second row
        row[#row + 1] = { id = "numbers", label = "Nums", style = self.show_numbers and "toggle_on" or nil }
    else
        row[#row + 1] = s.main_line and { id = "numbers", label = "Nums", style = self.show_numbers and "toggle_on" or nil }
                                    or { id = "mainline", label = "Main" }
    end
    if self.chat then row[#row + 1] = { id = "chat", label = "Chat" } end
    if self.try_moves then row[#row + 1] = { id = "tryout", label = "Play out" } end      -- a DGS game waiting for the opponent
    local rows = { row }
    if self.play_out then
        rows[2] = {
            { id = "play", label = "Play out", style = self.playing and "toggle_on" or "primary" },
            { id = "pass", label = "Pass", enabled = self.playing },
            { id = "undo", label = "Undo", enabled = m:can_undo() },
            { id = "note", label = "Note" },
            { id = "mark", label = "Mark", enabled = s.can_prev },
            { id = "label", label = "Label", enabled = not s.main_line },
            { id = "tree", label = "Tree" },
            { id = "mainline", label = "Main", enabled = not s.main_line },
        }
        -- what this move and this branch were called, then whose turn it is when playing
        local parts = {}
        if s.judgement then parts[#parts + 1] = s.judgement.symbol .. " " .. s.judgement.name end
        if s.branch ~= "" then parts[#parts + 1] = "[" .. s.branch .. "]" end
        if self.message then parts = { self.message }
        elseif self.playing then parts[#parts + 1] = (s.to_move == "B" and "Black" or "White") .. " to play" end
        if status ~= "" and not self.message then parts[#parts + 1] = status end
        status = table.concat(parts, "  \194\183  ")
    else
        row[#row + 1] = { id = "note", label = "Note" }
    end
    if status == "" or status == nil then
        local lm = Last.text(s.last, s.size, s.move_number)
        status = lm and ("Last move: " .. lm) or ""
    end

    return {
        title = self.title or (s.black.name .. " vs " .. s.white.name),
        counter = s.move_number .. " / " .. s.total,
        black = { name = s.black.name, rank = s.black.rank, captures = s.captures.B },
        white = { name = s.white.name, rank = s.white.rank, captures = s.captures.W },
        to_move = s.to_move, board = board, show_numbers = self.show_numbers,
        status = status, comment = text,
        bottom = { kind = "buttons", rows = rows },
        back_button = self.back_button,
        timeline = { total = s.total, current = s.move_number },
    }
end

-- ---------------------------------------------------------------------------
-- Input
-- ---------------------------------------------------------------------------

function Controller:board_tap(col, row)
    self.message = nil
    if self.playing then                    -- a new move starts a branch; a known one is followed
        local node, why = self.model:play_move(col, row)
        if not node then self.message = REASONS[why] or ("Cannot play there (" .. tostring(why) .. ")") end
        return
    end
    local s = self.model:state()
    for _, v in ipairs(s.variations) do                      -- tap a lettered point to follow that variation
        if v.col == col and v.row == row then self.model:enter_variation(v.index); return end
    end
end

function Controller:button(id)
    local m = self.model
    self.message = nil
    if id == "first" then m:first()
    elseif id == "prev" then m:prev()
    elseif id == "next" then m:next()
    elseif id == "last" then m:last()
    elseif id == "ahead10" then m:next(10)
    elseif id == "back10" then m:prev(10)
    elseif id == "mistake" then
        if not m:next_mistake() then
            if not m:prev_mistake() or true then self.message = "No more mistakes after this point." end
        end
    elseif id == "cands" then m.show_candidates = not m.show_candidates
    elseif id == "numbers" then self.show_numbers = not self.show_numbers
    elseif id == "mainline" then m:to_main_line()
    elseif id == "play" then self.playing = not self.playing
    elseif id == "pass" then
        if self.playing then m:play_pass() end
    elseif id == "undo" then
        if m:can_undo() then m:delete_current() end
    elseif id == "mark" and self.choose_mark then
        local current = m:state().judgement
        self.choose_mark(current and current.id, function(choice)
            if choice then m:set_judgement(choice ~= "none" and choice or nil); self.on_change() end
        end)
    elseif id == "label" and self.ask_branch_name then
        if not m:branch_root() then self.message = "Step into a branch first, then label it."; return end
        self.ask_branch_name(m:branch_name(), function(text)
            if text ~= nil then m:set_branch_name(text); self.on_change() end
        end)
    elseif id == "tree" and self.show_tree then
        self.show_tree(m, function() self.on_change() end)
    elseif id == "chat" then
        if self.chat then self.chat() end
    elseif id == "tryout" then
        if self.try_moves then self.try_moves() end
    elseif id == "note" then
        self.edit_note(m.game.current:get("C", ""), function(text)
            if text ~= nil then m:set_comment(text); self.on_change() end
        end)
    end
end

function Controller:show_comment() self:button("note") end

-- A tap on the dots under the board
function Controller:goto_move(n) self.message = nil; self.model:goto_move(n) end

-- Back: save notes first if the reader changed anything
function Controller:back()
    if self.model.dirty and self.save then
        local ok, err = self.save(self.model:to_sgf())
        if ok then self.model.dirty = false
        else
            self.message = "Could not save: " .. tostring(err)
            return false
        end
    end
    return true
end

return Controller

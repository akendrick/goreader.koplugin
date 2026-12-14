--[[
    goreader/core/tryout.lua - trying moves before choosing one.

    The START is the position of the real game, where you are to move. Every first
    move tried from it opens a LINE with a letter of its own (A, B, C ...), kept
    until the game moves on. Going back to the start never loses anything.

        local t = Tryout.new{ sgf = text }      -- the start is the end of the game
        t:play(col, row)  t:pass()  t:to_start()  t:back()  t:forward()  t:goto_node(node)
        t:letter()        t:first_move()          t:delete()             t:cycle_mark()

    Pure: no drawing, so it is tested at a desk.
--]]

local SGF   = require("goreader.core.sgf")
local Model = require("goreader.ui.gamemodel")
local Lines = require("goreader.core.sgflines")

local Tryout = {}
Tryout.__index = Tryout

-- private SGF property: the letter of a line, so that it stays the same when another line is deleted
Tryout.LETTER = "GRL"
local LETTERS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
local MARKS = { "good", "bad", "interesting", "doubtful" }

function Tryout.new(opts)
    local game = assert(SGF.parse(assert(opts.sgf)), "unreadable game")
    game:go_to_end()
    local model = Model.new{ game = game }
    model.mark_played = true
    return setmetatable({ model = model, game = game, start = game.current, last_child = {} }, Tryout)
end

function Tryout:current() return self.game.current end
function Tryout:at_start() return self.game.current == self.start end

-- moves from the start to `node` (default: where you are)
function Tryout:depth(node)
    local n, d = node or self.game.current, 0
    while n and n ~= self.start do n, d = n.parent, d + 1 end
    return d
end

-- the first move of the line `node` is in, or nil at the start
function Tryout:line_root(node)
    local n = node or self.game.current
    if n == self.start then return nil end
    while n.parent and n.parent ~= self.start do n = n.parent end
    return n
end

function Tryout.letter_of(node) return node and node.props[Tryout.LETTER] and node.props[Tryout.LETTER][1] end
function Tryout:letter() return Tryout.letter_of(self:line_root()) end

local function free_letter(self)
    local used = {}
    for _, c in ipairs(self.start.children) do if Tryout.letter_of(c) then used[Tryout.letter_of(c)] = true end end
    for i = 1, #LETTERS do
        local l = LETTERS:sub(i, i)
        if not used[l] then return l end
    end
    return "?"
end

local function arrived(self, node)
    if node.parent == self.start and not Tryout.letter_of(node) then node.props[Tryout.LETTER] = { free_letter(self) } end
    if node.parent then self.last_child[node.parent] = node end
end

-- Take in lines saved earlier (first moves from the start, with all after them); each keeps its letter if it is free
function Tryout:adopt(branches)
    for _, branch in ipairs(branches or {}) do
        local before = #self.start.children
        local mine = Tryout.letter_of(branch)
        branch.props[Tryout.LETTER] = nil
        local node = Lines.merge(self.start, branch)
        if #self.start.children > before then
            local used = {}
            for _, c in ipairs(self.start.children) do if Tryout.letter_of(c) then used[Tryout.letter_of(c)] = true end end
            node.props[Tryout.LETTER] = { (mine and not used[mine]) and mine or free_letter(self) }
        end
    end
end

-- Play a stone for the side to move; a move already tried here is simply followed
function Tryout:play(col, row)
    local node, why = self.model:play_move(col, row)
    if not node then return nil, why end
    arrived(self, node)
    return node
end

function Tryout:pass()
    local here = self.game.current
    local colour = self.game:current_color()
    for _, child in ipairs(here.children) do
        local c, coord = child:move()
        if c == colour and coord and not SGF.sgf_to_coord(coord, self.game.board_size) then
            self.game.current = child
            arrived(self, child)
            return child
        end
    end
    local node = self.model:play_pass()
    arrived(self, node)
    return node
end

function Tryout:to_start() self.game.current = self.start end

function Tryout:back()
    if self:at_start() then return false end
    self.last_child[self.game.current.parent] = self.game.current
    self.game.current = self.game.current.parent
    return true
end

-- the way you last went from here, else the first
function Tryout:forward()
    local here = self.game.current
    local nxt = self.last_child[here]
    if not nxt or nxt.parent ~= here then nxt = here.children[1] end
    if not nxt then return false end
    self.game.current = nxt
    return true
end

function Tryout:goto_node(node)
    self.game.current = node
    local n = node
    while n ~= self.start and n.parent do self.last_child[n.parent] = n; n = n.parent end
end

-- Take out the move you are on and all that follows it; you are left on the move before
function Tryout:delete()
    if self:at_start() then return false end
    local node = self.game.current
    self.last_child[node.parent] = nil
    return self.model:delete_current()
end

function Tryout:clear()
    self.start.children = {}
    self.game.current = self.start
    self.last_child = {}
end

-- ! then ? then !? then ?! then nothing
function Tryout:cycle_mark()
    if self:at_start() then return false end
    local now = Model.judgement_of(self.game.current)
    local i = 0
    for k, id in ipairs(MARKS) do if now and now.id == id then i = k end end
    self.model:set_judgement(MARKS[i + 1])
    return true
end

local function move_of(self, node)
    local colour, coord = node:move()
    if not colour then return nil end
    local c = coord and SGF.sgf_to_coord(coord, self.game.board_size)
    if c then return { col = c.col, row = c.row, color = colour } end
    return { pass = true, color = colour }
end

-- The move that opens the line you are in: what "choose this" sends back to the game
function Tryout:first_move()
    local root = self:line_root()
    return root and move_of(self, root) or nil
end

-- The lines tried: { { letter, node, col, row | pass } } in the order they were tried
function Tryout:lines()
    local out = {}
    for _, child in ipairs(self.start.children) do
        local m = move_of(self, child) or {}
        out[#out + 1] = { letter = Tryout.letter_of(child) or "?", node = child, col = m.col, row = m.row, pass = m.pass, color = m.color }
    end
    return out
end

-- How many moves the line runs, along the way you last went
function Tryout:line_length()
    local n = self.game.current
    while true do
        local nxt = self.last_child[n]
        if not nxt or nxt.parent ~= n then nxt = n.children[1] end
        if not nxt then return self:depth(n) end
        n = nxt
    end
end

--[[ What the board shows: the stones, the moves of this line numbered 1, 2, 3 ...
     and letters on the points tried from here (A, B, C at the start; a, b further on). ]]
function Tryout:board_state()
    local s = self.model:state()
    local numbers, path, n = {}, {}, self.game.current
    while n and n ~= self.start do table.insert(path, 1, n); n = n.parent end
    for i, node in ipairs(path) do
        local m = move_of(self, node)
        if m and m.col then numbers[m.col .. "," .. m.row] = i end
    end
    local choices = {}
    local here = self.game.current
    if here == self.start then
        for _, l in ipairs(self:lines()) do
            if l.col then choices[#choices + 1] = { col = l.col, row = l.row, label = l.letter, color = l.color, grey = true } end
        end
    elseif #here.children > 1 then
        for i, child in ipairs(here.children) do
            local m = move_of(self, child)
            if m and m.col then choices[#choices + 1] = { col = m.col, row = m.row, label = LETTERS:sub(i, i):lower(), color = m.color, grey = true } end
        end
    end
    local board = {}
    for r = 1, s.size do
        board[r] = {}
        for c = 1, s.size do board[r][c] = s.board[r][c] or false end
    end
    local tried = {}                                    -- every stone played from the start is grey
    for key in pairs(numbers) do
        local c, r = key:match("^(%d+),(%d+)$")
        if board[tonumber(r)][tonumber(c)] then tried[key] = true end
    end
    return { size = s.size, board = board, last = s.last, numbers = numbers, variations = choices, tried = tried }, s
end

return Tryout

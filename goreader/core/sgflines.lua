--[[
    goreader/core/sgflines.lua - the reader's tried lines inside a game's SGF.

    A move the reader tried is marked with the private property GRP (see
    ui/gamemodel.lua): it is a variation, never part of the game itself. These
    functions let one file hold the game AND every line tried in it:

        keep(new_text, old_text, skip)  new_text with the lines (and notes) of old_text on top
        strip(text)                     the game alone, without any tried line
        branches(text, path)            the lines tried at one position
--]]

local SGF = require("goreader.core.sgf")

local Lines = {}

local MARK = "GRP"
local NOTES = { "C", "N", "TE", "BM", "IT", "DO" }       -- what the reader may have written on a move

function Lines.has(text) return type(text) == "string" and text:find(MARK .. "[", 1, true) ~= nil end

local function real_child(node)
    for _, c in ipairs(node.children) do if not c.props[MARK] then return c end end
end

local function move_key(node)
    local colour, coord = node:move()
    if not colour then return "-" end
    if coord == "tt" then coord = "" end                -- the other way of writing a pass
    return colour .. coord
end

local function add_notes(into, from)
    for _, k in ipairs(NOTES) do
        if from.props[k] and not into.props[k] then into.props[k] = from.props[k] end
    end
end

-- Put `branch` (a move and all after it) under `node`: moves already there are shared, the rest is added
function Lines.merge(node, branch)
    local key = move_key(branch)
    for _, c in ipairs(node.children) do
        if move_key(c) == key then
            add_notes(c, branch)
            for _, child in ipairs(branch.children) do Lines.merge(c, child) end
            return c
        end
    end
    branch.parent = node
    node.children[#node.children + 1] = branch
    return branch
end

--[[ new_text with everything tried in old_text added to it. A tried move that was then really played becomes that
     real move, and what followed it in the line stays as a variation. `skip` (optional) is the number of moves from
     the start of a position whose old lines must NOT come back: new_text has the say there. Never loses new_text. ]]
function Lines.keep(new_text, old_text, skip)
    if not Lines.has(old_text) then return new_text end
    local ok, out = pcall(function()
        local a, b = SGF.parse(new_text), SGF.parse(old_text)
        local na, nb, depth = a.root, b.root, 0
        while na and nb do
            add_notes(na, nb)
            local tried = {}
            for _, c in ipairs(nb.children) do if c.props[MARK] then tried[#tried + 1] = c end end
            if depth ~= skip then
                for _, c in ipairs(tried) do Lines.merge(na, c) end
            end
            local nxt = real_child(nb)
            if not nxt then break end
            local key, follow = move_key(nxt), nil
            for _, c in ipairs(na.children) do
                if not c.props[MARK] and move_key(c) == key then follow = c; break end
            end
            na, nb, depth = follow, nxt, depth + 1
        end
        return SGF.write(a)
    end)
    if ok and type(out) == "string" then return out end
    return new_text
end

-- The game without the tried lines (the text itself when there are none)
function Lines.strip(text)
    if not Lines.has(text) then return text end
    local ok, out = pcall(function()
        local game = SGF.parse(text)
        local stack = { game.root }
        while #stack > 0 do
            local node = table.remove(stack)
            for i = #node.children, 1, -1 do
                if node.children[i].props[MARK] then table.remove(node.children, i)
                else stack[#stack + 1] = node.children[i] end
            end
        end
        return SGF.write(game)
    end)
    if ok and type(out) == "string" then return out end
    return text
end

-- The nodes from the root to `node`, root first
function Lines.path(node)
    local out = {}
    while node do table.insert(out, 1, node); node = node.parent end
    return out
end

--[[ The lines saved in `text` at the position reached by `path` (Lines.path of a node in the same game):
     the first move of each, with all after it. Empty when the file is not about that position. ]]
function Lines.branches(text, path)
    local out = {}
    if not Lines.has(text) then return out end
    local game = SGF.parse(text)
    if not game then return out end
    local node = game.root
    for i = 2, #path do
        local key, follow = move_key(path[i]), nil
        for _, c in ipairs(node.children) do
            if not c.props[MARK] and move_key(c) == key then follow = c; break end
        end
        if not follow then return out end
        node = follow
    end
    for _, c in ipairs(node.children) do if c.props[MARK] then out[#out + 1] = c end end
    return out
end

return Lines

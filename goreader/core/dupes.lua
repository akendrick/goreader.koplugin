--[[
    goreader/core/dupes.lua - copies of the same game among the saved games.

    Two files are copies when they are the same size of board, have the same players and the same moves from the start (one may be
    a game still going that the other has finished: its moves are the beginning of the longer one). What was written on them
    (comments, an engine's notes, tried lines) does not matter: that is what merging brings together.

        Dupes.moves_key(text)          the moves of the game's main line, as one string (for the comparison)
        Dupes.groups(entries)          { { entry, ... }, ... } each with 2 or more copies, the one to keep first
        Dupes.keeper(group)            the entry to keep
        Dupes.score(entry)             how much a copy knows
--]]
local SGF = require("goreader.core.sgf")

local Dupes = {}

Dupes.MIN_MOVES = 6                     -- shorter "games" are not told apart reliably

function Dupes.moves_key(text)
    local game = SGF.parse(text)
    if not game then return "", 0 end
    local parts, node = {}, game.root.children[1]
    while node do
        if not node.props.GRP then
            local colour, coord = node:move()
            if colour then parts[#parts + 1] = colour .. (coord == "tt" and "" or coord) end
        end
        node = node.children[1]
    end
    return table.concat(parts, ";"), #parts
end

local function is_copy(long, short, n)
    if n < Dupes.MIN_MOVES then return false end
    return short == long or long:sub(1, #short + 1) == short .. ";"
end

-- How much a copy knows: an engine's review, comments, tried lines, and how long the game is
function Dupes.score(e)
    return (e.analysed and 1000 or 0) + (e.comments or 0) * 20 + (e.line_count or 0) * 50 + (e.nmoves or 0) + #(e.tags or {}) * 5
end

-- The one to keep: the file that Dragon Go Server keeps up to date if there is one (dgs-...), else the one that knows most
function Dupes.keeper(group)
    local best
    for _, e in ipairs(group) do
        local mine = (e.file or ""):find("^dgs%-") and 1 or 0
        local theirs = best and ((best.file or ""):find("^dgs%-") and 1 or 0) or -1
        if not best or mine > theirs or (mine == theirs and Dupes.score(e) > Dupes.score(best))
           or (mine == theirs and Dupes.score(e) == Dupes.score(best) and (e.added or 0) > (best.added or 0)) then
            best = e
        end
    end
    return best
end

function Dupes.groups(entries)
    local buckets, order = {}, {}
    for _, e in ipairs(entries) do
        if e.key and e.key ~= "" then
            local k = tostring(e.size) .. "|" .. (e.black or ""):lower() .. "|" .. (e.white or ""):lower()
            if not buckets[k] then buckets[k] = {}; order[#order + 1] = k end
            table.insert(buckets[k], e)
        end
    end
    local out = {}
    for _, k in ipairs(order) do
        local list = buckets[k]
        table.sort(list, function(a, b)
            if (a.nmoves or 0) ~= (b.nmoves or 0) then return (a.nmoves or 0) > (b.nmoves or 0) end
            return (a.file or "") < (b.file or "")
        end)
        local groups = {}
        for _, e in ipairs(list) do
            local placed = false
            for _, g in ipairs(groups) do
                if is_copy(g[1].key, e.key, e.nmoves or 0) then g[#g + 1] = e; placed = true; break end
            end
            if not placed then groups[#groups + 1] = { e } end
        end
        for _, g in ipairs(groups) do
            if #g >= 2 then
                local keep = Dupes.keeper(g)
                table.sort(g, function(a, b)
                    if a == keep then return true elseif b == keep then return false end
                    return (a.file or "") < (b.file or "")
                end)
                out[#out + 1] = g
            end
        end
    end
    table.sort(out, function(a, b) return (a[1].added or 0) > (b[1].added or 0) or ((a[1].added or 0) == (b[1].added or 0) and a[1].file > b[1].file) end)
    return out
end

return Dupes

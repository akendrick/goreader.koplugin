--[[
    goreader/core/sgfmerge.lua - put what one copy of a game knows into another copy of the same game.

        Merge.games(keep_text, other_text) -> merged text | nil, why

    The first game stays as it is. From the other: the properties it has that the first has not (comments, an engine's notes, marks,
    names of lines), the comment on a move too when the two differ (the second below a line "---"), and every variation or tried
    line that is not in the first, with what comes after it. Moves that both have are shared, so a game saved twice gives one game.
--]]
local SGF = require("goreader.core.sgf")

local Merge = {}

local function move_key(node)
    local colour, coord = node:move()
    if not colour then return "-" end
    if coord == "tt" then coord = "" end                -- the other way of writing a pass
    return colour .. coord .. (node.props.GRP and "*" or "")     -- a line the reader tried is not the game's own move
end

local function copy_values(values)
    local out = {}
    for i, v in ipairs(values) do out[i] = v end
    return out
end

local function clone(node, parent)
    local n = SGF.Node.new(parent)
    for k, v in pairs(node.props) do n.props[k] = copy_values(v) end
    for _, c in ipairs(node.children) do n.children[#n.children + 1] = clone(c, n) end
    return n
end

local function merge_node(dst, src)
    for k, v in pairs(src.props) do
        if dst.props[k] == nil then
            dst.props[k] = copy_values(v)
        elseif k == "C" and dst.props.C[1] ~= v[1] and not dst.props.C[1]:find(v[1], 1, true) then
            dst.props.C[1] = dst.props.C[1] .. "\n---\n" .. v[1]
        end
    end
    for _, c in ipairs(src.children) do
        local key, found = move_key(c), nil
        for _, d in ipairs(dst.children) do if move_key(d) == key then found = d; break end end
        if found then merge_node(found, c)
        else dst.children[#dst.children + 1] = clone(c, dst) end
    end
end

function Merge.games(keep_text, other_text)
    local keep, other = SGF.parse(keep_text), SGF.parse(other_text)
    if not keep then return nil, "the game to keep cannot be read" end
    if not other then return nil, "a copy cannot be read" end
    merge_node(keep.root, other.root)
    return SGF.write(keep)
end

return Merge

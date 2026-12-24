--[[
    goreader/ui/dgs_diagram.lua - draws a diagram from a Dragon Go Server message (core/dgs_diagram.lua): the part of the board that
    was written, its edges, the stones, the marks, move numbers, letters and territory.

        Painter.size(diagram, max_w, max_h, mm)          -> cell, width, height
        Painter.paint(bb, x, y, diagram, cell)
--]]
local Kit = require("goreader.ui.kit")

local Painter = {}

function Painter.size(d, max_w, max_h, mm)
    local cols, rows = math.max(1, d.cols), math.max(1, #d.rows)
    local cell = math.floor(math.min(max_w / cols, max_h / rows, mm(8)))
    cell = math.max(6, cell)
    return cell, cell * cols, cell * rows
end

local STONE = { X = "B", O = "W", B = "B", W = "W", ["#"] = "B", ["@"] = "W", Y = "B", Q = "W", Z = "B", P = "W" }
local MARK = { B = "circle", W = "circle", C = "circle", ["#"] = "square", ["@"] = "square", S = "square",
               Y = "triangle", Q = "triangle", T = "triangle", Z = "cross", P = "cross", M = "cross" }
local TERRITORY = { A = "B", V = "W", ["~"] = "neutral", ["="] = "dame" }

-- The point is on the board (a blank cell is not)
local function on_board(c) return c ~= nil and c ~= "_" and c ~= "-" end

local function mark(bb, cx, cy, r, shape, colour, ground)
    local w = math.max(2, math.floor(r * 0.22))
    if shape == "circle" then
        bb:paintCircle(cx, cy, math.floor(r * 0.62), colour)
        bb:paintCircle(cx, cy, math.max(1, math.floor(r * 0.62) - w), ground)
    elseif shape == "square" then
        local h = math.floor(r * 0.5)
        Kit.border(bb, cx - h, cy - h, 2 * h, 2 * h, w, colour)
    elseif shape == "triangle" or shape == "cross" then
        local h = math.floor(r * 0.6)
        local function line(x1, y1, x2, y2)
            local n = math.max(math.abs(x2 - x1), math.abs(y2 - y1), 1)
            for i = 0, n do bb:paintRect(math.floor(x1 + (x2 - x1) * i / n - w / 2), math.floor(y1 + (y2 - y1) * i / n - w / 2), w, w, colour) end
        end
        if shape == "cross" then line(cx - h, cy - h, cx + h, cy + h); line(cx + h, cy - h, cx - h, cy + h)
        else line(cx, cy - h, cx - h, cy + math.floor(h * 0.7)); line(cx - h, cy + math.floor(h * 0.7), cx + h, cy + math.floor(h * 0.7)); line(cx + h, cy + math.floor(h * 0.7), cx, cy - h) end
    end
end

function Painter.paint(bb, x, y, d, cell)
    local half = math.floor(cell / 2)
    local r = math.floor(cell * 0.46)
    local thin = math.max(1, math.floor(cell * 0.04))
    local function at(c, row) return d.rows[row] and d.rows[row][c] end
    for row = 1, #d.rows do
        for c = 1, d.cols do
            local ch = at(c, row)
            if on_board(ch) then
                local cx, cy = x + (c - 1) * cell + half, y + (row - 1) * cell + half
                -- lines to the neighbours; past the last written point they run on to the cell's edge unless the board ends there
                local left = c > 1 and on_board(at(c - 1, row)) or (not d.edges.left)
                local right = c < d.cols and on_board(at(c + 1, row)) or (not d.edges.right)
                local up = row > 1 and on_board(at(c, row - 1)) or (not d.edges.top)
                local down = row < #d.rows and on_board(at(c, row + 1)) or (not d.edges.bottom)
                local ex = (d.edges.left and c == 1) or (d.edges.right and c == d.cols)
                local ey = (d.edges.top and row == 1) or (d.edges.bottom and row == #d.rows)
                if left then bb:paintRect(cx - half, cy, half + 1, ey and thin * 2 or thin, Kit.BLACK) end
                if right then bb:paintRect(cx, cy, cell - half, ey and thin * 2 or thin, Kit.BLACK) end
                if up then bb:paintRect(cx, cy - half, ex and thin * 2 or thin, half + 1, Kit.BLACK) end
                if down then bb:paintRect(cx, cy, ex and thin * 2 or thin, cell - half, Kit.BLACK) end
                if ch == "," then bb:paintCircle(cx, cy, math.max(2, math.floor(cell * 0.11)), Kit.BLACK) end
                local stone, label = STONE[ch], nil
                local number = tonumber(ch)
                if number then
                    if number == 0 then number = 10 end
                    local odd = number % 2 == 1
                    stone = odd and d.first or (d.first == "B" and "W" or "B")
                    label = tostring(number)
                end
                if stone then
                    bb:paintCircle(cx, cy, r, Kit.BLACK)
                    if stone == "W" then bb:paintCircle(cx, cy, r - math.max(2, math.floor(cell * 0.06)), Kit.WHITE) end
                end
                local t = TERRITORY[ch]
                if t then
                    local s = math.max(4, math.floor(cell * 0.34))
                    if t == "B" then Kit.fill(bb, cx - s / 2, cy - s / 2, s, s, Kit.BLACK)
                    elseif t == "W" then Kit.fill(bb, cx - s / 2, cy - s / 2, s, s, Kit.WHITE); Kit.border(bb, cx - s / 2, cy - s / 2, s, s, 2, Kit.BLACK)
                    elseif t == "neutral" then Kit.fill(bb, cx - s / 2, cy - s / 2, s, s, Kit.MID)
                    else mark(bb, cx, cy, r, "cross", Kit.GRAY, Kit.WHITE) end
                elseif MARK[ch] then
                    mark(bb, cx, cy, r, MARK[ch], stone == "B" and Kit.WHITE or Kit.BLACK, stone == "B" and Kit.BLACK or Kit.WHITE)
                end
                if ch:match("%l") then
                    Kit.fill(bb, cx - math.floor(cell * 0.28), cy - math.floor(cell * 0.3), math.floor(cell * 0.56), math.floor(cell * 0.6), Kit.WHITE)
                    label = ch
                end
                if label then Kit.text_centered(bb, cx, cy, label, math.floor(cell * 0.55), stone == "B" and Kit.WHITE or Kit.BLACK, true) end
            end
        end
    end
end

return Painter

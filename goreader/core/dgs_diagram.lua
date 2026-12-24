--[[
    goreader/core/dgs_diagram.lua - the board diagrams inside Dragon Go Server messages: <igoban SL1> ... </igoban>, which DGS says is
    based on Sensei's Library's diagram format. Each line of the board starts with "$$"; cells are separated by spaces.

        Diagram.split(text)  -> { { text = "..." }, { diagram = {...} }, ... }   the message cut into words and pictures
        Diagram.parse(block) -> { title, first = "B"|"W", rows = { {cell, ...}, ... }, cols, edges = {top,bottom,left,right}, notes = {} }

    Cells: "." empty, "," star point, "X" black, "O" white, "1".."9","0" (=10) numbered moves, "a".."z" letters on points;
    stones with a mark: B W circle, # @ square, Y Q triangle, Z P cross; a mark on an empty point: C circle, S square, T triangle,
    M cross; territory: A Black's, V White's, ~ neutral, = dame (DGS's legend TA, TV, T~, T=); "_" is off the board.
    Pure: no KOReader.
--]]
local Diagram = {}

local function trim(s) return (s:match("^%s*(.-)%s*$")) end

function Diagram.parse(block)
    local d = { first = "B", rows = {}, cols = 0, edges = {}, notes = {} }
    local header_seen = false
    for line in (block .. "\n"):gmatch("([^\n]*)\n") do
        local body = line:match("^%s*%$%$(.*)$")
        if not body then
            local note = trim(line:gsub("^%s*Text:%s*", ""):gsub("^%s*%%%%+%s*", ""))
            if note ~= "" then d.notes[#d.notes + 1] = note end
        else
            body = body:gsub("\\", "")
            local flags, title = body:match("^%s*([BWcm%d]+)(.*)$")
            if not header_seen and #d.rows == 0 and flags and flags:match("^[BWc]") and (title == "" or title:match("^%s")) then
                header_seen = true
                if flags:sub(1, 1) == "W" then d.first = "W" end
                title = trim(title)
                if title ~= "" then d.title = title end
            elseif body:match("^[%s%+%-]*$") and body:match("[%+%-]") then
                if #d.rows == 0 then d.edges.top = true else d.edges.bottom = true end
            else
                local row = trim(body)
                if row:sub(1, 1) == "|" then d.edges.left = true; row = row:sub(2) end
                if row:sub(-1) == "|" then d.edges.right = true; row = row:sub(1, -2) end
                local cells = {}
                for token in row:gmatch("%S+") do
                    local linked = token:match("^%[([^|%]]+)|")             -- [2|SomePage]: a link on a point
                    local c = linked or token
                    cells[#cells + 1] = c:sub(1, 1)
                end
                if #cells > 0 then
                    d.rows[#d.rows + 1] = cells
                    if #cells > d.cols then d.cols = #cells end
                end
            end
        end
    end
    if #d.rows == 0 then return nil end
    return d
end

--[[ The text of a message with its diagrams taken out, in order. Text is returned as it came (the caller cleans the HTML). ]]
function Diagram.split(text)
    local s = tostring(text or ""):gsub("\r", ""):gsub("&lt;%s*(/?)%s*igoban(.-)&gt;", "<%1igoban%2>"):gsub("<%s*[bB][rR]%s*/?%s*>\n?", "\n")
    local parts, pos = {}, 1
    while true do
        local a, b, inner = s:find("<igoban[^>]*>(.-)</igoban>", pos)
        if not a then break end
        if a > pos then parts[#parts + 1] = { text = s:sub(pos, a - 1) } end
        local d = Diagram.parse(inner)
        if d then parts[#parts + 1] = { diagram = d } else parts[#parts + 1] = { text = inner } end
        pos = b + 1
    end
    if pos <= #s then parts[#parts + 1] = { text = s:sub(pos) } end
    return parts
end

return Diagram

--[[
    goreader/book/bookinfo.lua - what an EPUB says about itself (its "book jacket") and how many interactive diagrams it has.

        Info.parse_opf(xml)                 -> { title, author, publisher, language, date, identifier, description }
        Info.diagrams(names, read)          -> number of interactive diagrams (of a prepared copy, or of a book as it came)
        Info.read(archiver, epub_path)      -> the fields above plus `diagrams`, or nil, why

    `names` is the list of paths in the zip and `read(path)` the bytes of one (so a test needs no archive).
--]]
local Gobooks = require("goreader.book.gobooks")

local Info = {}

local function unescape(s)
    s = s:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&apos;", "'")
    s = s:gsub("&#(%d+);", function(n) n = tonumber(n); return n < 128 and string.char(n) or "" end)
    s = s:gsub("<[^>]*>", " "):gsub("&amp;", "&")                   -- a description is often markup written as text
    return (s:gsub("%s+", " "):match("^%s*(.-)%s*$"))
end

-- The text of the first <dc:name ...>...</dc:name> of the package file, or nil
local function dc(xml, name)
    local body = xml:match("<dc:" .. name .. "[^>]*>(.-)</dc:" .. name .. ">")
    if not body then return nil end
    body = unescape(body)
    return body ~= "" and body or nil
end

function Info.parse_opf(xml)
    xml = tostring(xml or "")
    local authors = {}
    for body in xml:gmatch("<dc:creator[^>]*>(.-)</dc:creator>") do
        local a = unescape(body)
        if a ~= "" then authors[#authors + 1] = a end
    end
    local description = dc(xml, "description")
    if description and #description > 300 then description = description:sub(1, 297):gsub("[\128-\191]*$", "") .. "..." end
    return {
        title = dc(xml, "title"), author = #authors > 0 and table.concat(authors, ", ") or nil,
        publisher = dc(xml, "publisher"), language = dc(xml, "language"), date = dc(xml, "date"),
        identifier = dc(xml, "identifier"), description = description,
    }
end

local function count(text, pattern)
    local n = 0
    for _ in text:gmatch(pattern) do n = n + 1 end
    return n
end

-- A prepared copy keeps every diagram in a side file; a book as it came has them in its chapters
function Info.diagrams(names, read)
    local side, total = false, 0
    for _, path in ipairs(names) do
        if path:match("^META%-INF/goreader/.+%.figs$") then
            side = true
            local text = read(path)
            if text then total = total + count(text, "<!%-%-GOREADER%-FIG %d+%-%->") end
        end
    end
    if side then return total end
    for _, path in ipairs(names) do
        if path:lower():match("%.x?html?$") and not path:find("^META%-INF/") then
            local text = read(path)
            if text and Gobooks.is_gobooks(text) then total = total + #Gobooks.figures(text) end
        end
    end
    return total
end

function Info.read(archiver, epub_path)
    local reader = archiver.Reader:new()
    if not reader:open(epub_path) then return nil, "unreadable" end
    local names, real = {}, {}
    for entry in reader:iterate() do
        if entry.mode == "file" then names[#names + 1] = entry.path; real[entry.path:lower()] = entry.path end
    end
    local function read(path)
        local p = real[path:lower()]
        return p and reader:extractToMemory(p) or nil
    end
    local container = read("META-INF/container.xml")
    local opf_path = container and container:match('full%-path%s*=%s*"([^"]+)"')
    local info = opf_path and Info.parse_opf(read(opf_path) or "") or {}
    info.diagrams = Info.diagrams(names, read)
    reader:close()
    return info
end

return Info

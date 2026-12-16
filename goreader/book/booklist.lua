--[[
    goreader/book/booklist.lua - the Go books on the device, for a menu.

    KOReader on a Kobo can show a "virtual library" instead of folders, so a
    GOReader menu lists the books folder itself and opens a book directly.
--]]

local Booklist = {}

Booklist.DEFAULT_DIR = require("goreader.services.paths").under("/.goreader/books")
-- The visible folder for Go books: GOReader creates it, looks in it first of all, and says so when it finds nothing
Booklist.DROP_DIR = require("goreader.services.paths").under("/GOReader/Go books")

-- "sg0189_sg_shup_sample (GOReader).epub" -> "sg0189 sg shup sample"
function Booklist.title(file_name)
    local t = file_name:gsub("%.[eE][pP][uU][bB]$", ""):gsub("%s*%(GOReader%)%s*$", ""):gsub("%.[kK][eE][pP][uU][bB]$", "")
    t = t:gsub("[_]+", " "):gsub("%s+", " ")
    return (t:match("^%s*(.-)%s*$"))
end

--[[ lfs: anything with dir(path) and attributes(path) like LuaFileSystem.
     Returns a list of { title, path, prepared, size } sorted by title, or
     nil + reason when the folder cannot be read. ]]
function Booklist.scan(dir, lfs)
    dir = (dir or Booklist.DEFAULT_DIR):gsub("/+$", "")
    local attr = lfs.attributes(dir)
    if not attr or attr.mode ~= "directory" then return nil, "no_folder" end
    local ok, iter, state = pcall(lfs.dir, dir)
    if not ok then return nil, "unreadable" end
    local out = {}
    for name in iter, state do
        if name:lower():match("%.epub$") and not name:match("^%.") then
            local path = dir .. "/" .. name
            local a = lfs.attributes(path)
            if a and a.mode == "file" then
                out[#out + 1] = { title = Booklist.title(name), path = path, file = name,
                                  prepared = name:find("(GOReader)", 1, true) ~= nil, size = a.size }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.title:lower() ~= b.title:lower() then return a.title:lower() < b.title:lower() end
        return a.file < b.file
    end)
    return out
end

-- ---------------------------------------------------------------------------
-- The same book under different file names
-- ---------------------------------------------------------------------------

local function plain(text)
    return (text:lower():gsub("[^%w\128-\255]+", " "):gsub("^ ", ""):gsub(" $", ""))
end

--[[ What a file name says the book is: { title, subtitle, volume, authors = {word = true} }.
     "5 Attack and Defense - Akira Ishida 9 dan, James Davies (GOReader).epub" and
     "Attack and Defense_ Elementary Go Series, Volume 5 - Akira Ishida 9 dan & James Davies.kepub.epub"
     are one book. ("_" is what a file name has where the title had a colon.) ]]
function Booklist.identity(file_name)
    local name = Booklist.title_raw(file_name)
    local title, author = name:match("^(.*) %- (.-)$")
    title, author = title or name, author or ""
    title = title:gsub(",%s*[Tt]he$", ""):gsub("^[Tt]he%s+", "")
    local main, subtitle = title:match("^(.-)%s*[_:]%s*(.*)$")
    main, subtitle = main or title, subtitle or ""
    local volume = subtitle:lower():match("volume%s+(%d+)") or main:lower():match("volume%s+(%d+)")
    local number, rest = main:match("^(%d+)%s+(.+)$")          -- "5 Attack and Defense": the series number first
    if number then volume, main = volume or number, rest end
    main = main:gsub(",%s*[Vv]olume%s+%d+", "")
    local authors = {}
    for word in plain(author):gmatch("%S+") do
        if #word >= 3 and word ~= "dan" and word ~= "and" then authors[word] = true end
    end
    return { title = plain(main), subtitle = plain((subtitle:gsub(",%s*[Tt]he$", ""))), volume = volume, authors = authors }
end

function Booklist.title_raw(file_name)
    return (file_name:gsub("%.[eE][pP][uU][bB]$", ""):gsub("%s*%(GOReader%)%s*$", ""):gsub("%.[kK][eE][pP][uU][bB]$", ""))
end

-- The key a book's tags and the title and author the reader gave it are kept under: the same for a book and its prepared copy
function Booklist.key(file_name)
    return (Booklist.title_raw(file_name):lower():gsub("[_]+", " "):gsub("%s+", " "):match("^%s*(.-)%s*$"))
end

function Booklist.same_book(a, b)
    if a.title ~= b.title or a.title == "" then return false end
    if a.volume and b.volume and a.volume ~= b.volume then return false end
    if a.subtitle ~= "" and b.subtitle ~= "" and a.subtitle ~= b.subtitle and not (a.volume and b.volume) then return false end
    if next(a.authors) == nil or next(b.authors) == nil then return true end
    for word in pairs(a.authors) do
        if b.authors[word] then return true end
    end
    return false
end

--[[ One entry per book: { book = the copy to open, copies = { every copy } }, in the order given.
     The copy to open is the one already being read, else one already prepared, else the largest
     (the one most likely to have all its pictures). reading(book) -> true when it has a saved place. ]]
function Booklist.group(books, reading)
    local groups = {}
    local function rank(b)
        return (b.prepared and reading and reading(b)) and 3 or (b.prepared and 2 or 1)
    end
    for _, b in ipairs(books) do
        local id = Booklist.identity((b.source or b.path):match("([^/]+)$") or b.title)
        local found
        for _, g in ipairs(groups) do
            if Booklist.same_book(g.id, id) then found = g; break end
        end
        if not found then
            groups[#groups + 1] = { id = id, book = b, copies = { b } }
        else
            found.copies[#found.copies + 1] = b
            local better = rank(b) > rank(found.book)
            if better or (rank(b) == rank(found.book) and (b.size or 0) > (found.book.size or 0)) then found.book = b end
        end
    end
    return groups
end

function Booklist.size_text(bytes)
    if not bytes then return "" end
    if bytes >= 1048576 then return string.format("%.1f MB", bytes / 1048576) end
    return string.format("%d KB", math.max(1, math.floor(bytes / 1024 + 0.5)))
end

-- Menu rows for KOReader's Menu widget: { text, path }
function Booklist.menu_items(books)
    local items = {}
    for _, b in ipairs(books) do
        items[#items + 1] = {
            text = b.title .. (b.prepared and "" or (b.source and "  (prepares on first open)" or "  (not prepared)")),
            mandatory = Booklist.size_text(b.size),
            path = b.path, book = b,
        }
    end
    return items
end

return Booklist

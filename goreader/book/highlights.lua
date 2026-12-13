--[[
    goreader/book/highlights.lua - what you already marked in your Go books.

    KOReader keeps each book's highlights and notes beside the book, and the Pencil plugin its pen strokes.
    The Go Notes list shows them with your own notes, whichever book they are in. Read only: nothing here
    changes a book.
--]]

local Highlights = {}

--[[ books: entries of the Go books list { title, path, source }.
     read(path) -> { annotations = KOReader's list | nil, strokes = Pencil's list | nil } | nil
     Returns rows { book, chapter, quote, text, path, page, changed, topics, pencil = pages | nil }. ]]
function Highlights.collect(books, read)
    local rows, seen = {}, {}
    for _, b in ipairs(books) do
        for _, path in ipairs({ b.path, b.source }) do
            if path and not seen[path] then
                seen[path] = true
                local data = read(path)
                local title = (b.title or ""):gsub("%.kepub$", "")
                for _, a in ipairs(data and data.annotations or {}) do
                    -- a highlight has a drawer; a plain page bookmark is only listed when something was written
                    if (a.drawer and a.text) or (a.note and a.note ~= "") then
                        rows[#rows + 1] = {
                            book = title, chapter = a.chapter or "", quote = a.text or "", text = a.note or "",
                            path = path, page = a.pos0 or a.page, changed = (a.datetime_updated or a.datetime or ""):sub(1, 16),
                            topics = {},
                        }
                    end
                end
                local pages, order = {}, {}
                for _, s in ipairs(data and data.strokes or {}) do
                    local p = s.page
                    if p ~= nil and not pages[p] then pages[p] = true; order[#order + 1] = p end
                end
                for _, p in ipairs(order) do
                    rows[#rows + 1] = { book = title, chapter = "", quote = "", text = "", path = path, page = p,
                                        changed = "", topics = {}, pencil = tostring(p) }
                end
            end
        end
    end
    return rows
end

function Highlights.preview(r)
    if r.pencil then
        return "Pencil writing in the book" .. (r.pencil:match("^%d+$") and (", page " .. r.pencil) or "")
    end
    local s = (r.text ~= "" and r.text or r.quote):gsub("%s+", " ")
    if #s > 70 then s = s:sub(1, 67):gsub("[\128-\255]+$", "") .. "..." end
    return s
end

--[[ The two paragraphs before and the one after the place a note hangs on, so it can be understood without the
     book. xp is KOReader's position (".../p[12]/text().5"); text_at(xpointer) returns a paragraph's text. ]]
function Highlights.context(xp, text_at)
    local base, n = tostring(xp or ""):match("^(.*)/p%[(%d+)%]")
    if not base then return nil end
    n = tonumber(n)
    local function para(k)
        local ok, t = pcall(text_at, base .. "/p[" .. k .. "]")
        t = ok and type(t) == "string" and t:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "") or ""
        return t ~= "" and t or nil
    end
    local before, after = {}, {}
    for k = math.max(1, n - 2), n - 1 do before[#before + 1] = para(k) end
    after[1] = para(n + 1)
    return { before = table.concat(before, "\n\n"), here = para(n) or "", after = after[1] or "" }
end

return Highlights

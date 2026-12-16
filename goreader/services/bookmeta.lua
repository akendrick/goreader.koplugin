--[[
    goreader/services/bookmeta.lua - the title and author the reader gave a Go book, shown instead of what the file says.

    Kept beside the books in book_meta.json, by a key made from the file name (the same for a book and its prepared copy,
    see Booklist.key), so the book file itself is never changed.

        local meta = BookMeta.new(storage)
        meta:set(key, "Attack and Defense", "Akira Ishida")      meta:get(key) -> { title, author } | nil
        meta:clear(key)
--]]
local json = require("goreader.services.json")

local BookMeta = {}
BookMeta.__index = BookMeta

function BookMeta.new(storage)
    return setmetatable({ storage = storage, path = (storage.root or ".") .. "/book_meta.json", data = nil }, BookMeta)
end

function BookMeta:_load()
    if self.data then return self.data end
    local text = self.storage.read and self.storage:read(self.path)
    local ok, t = pcall(json.decode, text or "")
    self.data = (ok and type(t) == "table") and t or {}
    return self.data
end

function BookMeta:get(key)
    local m = self:_load()[key]
    if type(m) ~= "table" then return nil end
    return { title = m.title, author = m.author }
end

local function clean(s)
    s = tostring(s or ""):gsub("%s+", " "):match("^%s*(.-)%s*$")
    return #s > 0 and s:sub(1, 120) or nil
end

-- Set what is shown for a book; an empty title or author means "what the file says". Returns true, or nil and why.
function BookMeta:set(key, title, author)
    local data = self:_load()
    title, author = clean(title), clean(author)
    data[key] = (title or author) and { title = title, author = author } or nil
    if not self.storage.write then return nil, "no storage" end
    return self.storage:write(self.path, json.encode(data))
end

function BookMeta:clear(key) return self:set(key, nil, nil) end

return BookMeta

--[[
    goreader/book/open_redirect.lua - a Go book opens in GOReader, however it was opened.

    KOReader opens every book through ReaderUI:showReader, whether it is tapped in the file browser or in ZenOS, found in the
    history, or switched to from another book. This wraps that one method: an interactive Go book (an EPUB with gobooks.com
    diagrams) that has not been prepared is prepared first (a copy is written; the original is never changed) and the
    prepared copy is opened instead, with its live diagrams. A prepared copy that already exists is opened straight away (unless an older GOReader made it: then it is made again).

    Left alone, so that nothing else is ever slowed or changed:
      * anything that is not an .epub, and any book that is not a Go book;
      * a prepared copy (opened as it is; one made by an older GOReader is made again from its original, if that is found);
      * a book opened with "Open with" (the reader chose how to open it);
      * every book that is not a prepared copy, when the setting "Use GOReader for all Go Books" is off (an old prepared copy is still made
        again: it is GOReader's own file).

        Redirect.decide(file, { enabled, forced, lfs, books_dir, cache, classify, stale, find_source }) -> { action = "pass" | "open" | "prepare", ... }
        Redirect.install(opts)      -- wraps ReaderUI.showReader, once
--]]

local Lib = require("goreader.book.library_books")

local Redirect = {}

function Redirect.is_prepared_path(file)
    return file:find("(GOReader)", 1, true) ~= nil or file:find("/.goreader/books/", 1, true) ~= nil
end

-- What kind of EPUB `file` is, remembered by path, size and modification time (the same record the Go books list keeps)
function Redirect.kind_of(file, attrs, cache, classify)
    local c = cache[file]
    if not (c and c.size == attrs.size and c.mtime == attrs.modification) then
        local ok, kind = pcall(classify, file)
        c = { size = attrs.size, mtime = attrs.modification, kind = ok and kind or false }
        cache[file] = c
        cache.__changed = true
    end
    return c.kind
end

--[[ opts: enabled (bool), forced (bool: "Open with"), lfs, books_dir, cache (table, updated in place), classify(path) -> kind ]]
function Redirect.decide(file, opts)
    if opts.forced or type(file) ~= "string" then return { action = "pass" } end
    if not file:lower():match("%.epub$") then return { action = "pass" } end
    if Redirect.is_prepared_path(file) then
        -- a prepared copy opened as it is (ZenOS's current book, the history): one made by an older GOReader is made again from its
        -- original when that can be found, whatever "Use GOReader for all Go Books" says (the copy is GOReader's own file); otherwise
        -- it opens as it is
        local a = opts.lfs.attributes(file)
        if a and a.mode == "file" and opts.stale and opts.find_source then
            local stale = opts.stale(file)
            local src = stale and opts.find_source(file) or nil
            if opts.logger then opts.logger.info("GOReader: prepared copy " .. file .. ": old=" .. tostring(stale) .. ", original=" .. tostring(src)) end
            if src then return { action = "prepare", src = src, dst = file } end
        end
        return { action = "pass" }
    end
    if not opts.enabled then return { action = "pass" } end
    local a = opts.lfs.attributes(file)
    if not (a and a.mode == "file") then return { action = "pass" } end
    if Redirect.kind_of(file, a, opts.cache, opts.classify) ~= "original" then return { action = "pass" } end
    local dst = Lib.prepared_path(opts.books_dir, file)
    local d = opts.lfs.attributes(dst)
    if d and d.mode == "file" then
        -- a copy made by an older GOReader (stones missing in some diagrams) is made again from the original
        local stale = opts.stale and opts.stale(dst)
        if stale then return { action = "prepare", src = file, dst = dst } end
        return { action = "open", path = dst }
    end
    return { action = "prepare", src = file, dst = dst }
end

--[[ The original of a prepared copy "<name> (GOReader).epub": the file "<name>.epub" somewhere in `roots` (the prepared copy is named after it).
     A copy whose original is not found is not looked for again in this session (`gone`). ]]
function Redirect.find_source(prepared, roots, lfs, gone)
    if gone and gone[prepared] then return nil end
    local name = prepared:match("([^/]+)$") or prepared
    local base = name:match("^(.-)%s*%(GOReader%)%.[eE][pP][uU][bB]$")
    if not base or base == "" then return nil end
    local want = (base .. ".epub"):lower()
    for _, root in ipairs(roots or {}) do
        for _, f in ipairs(Lib.find_epubs(root, lfs)) do
            if (f.path:match("([^/]+)$") or ""):lower() == want and not Redirect.is_prepared_path(f.path) then return f.path end
        end
    end
    if gone then gone[prepared] = true end
    return nil
end

local CACHE_NAME = "/bookcache.json"

function Redirect.load_cache(root)
    local json = require("goreader.services.json")
    local f = io.open(root .. CACHE_NAME, "rb")
    if not f then return {} end
    local text = f:read("*a"); f:close()
    local ok, t = pcall(json.decode, text)
    return (ok and type(t) == "table") and t or {}
end

function Redirect.save_cache(root, cache)
    local json = require("goreader.services.json")
    cache.__changed = nil
    local f = io.open(root .. CACHE_NAME, "wb")
    if f then f:write(json.encode(cache)); f:close() end
end

--[[ Wrap ReaderUI.showReader (once). opts: ReaderUI, Env, root (where the cache lives), books_dir, lfs, archiver, UIManager,
     InfoMessage, enabled() -> bool; classify and prepare (for tests). Whatever goes wrong, the book opens the ordinary way. ]]
function Redirect.install(opts)
    local ReaderUI = opts.ReaderUI
    if rawget(ReaderUI, "_goreader_open_redirect") then return false end
    local original = ReaderUI.showReader
    ReaderUI._goreader_open_redirect = original
    local preparing = false
    local gone = {}                                                    -- prepared copies whose original was not found

    ReaderUI.showReader = function(self, file, provider, seamless, is_provider_forced, after_open_callback)
        local plain = function() return original(self, file, provider, seamless, is_provider_forced, after_open_callback) end
        local cache = Redirect.load_cache(opts.root)
        local ok, d = pcall(Redirect.decide, file, {
            enabled = opts.enabled(), forced = is_provider_forced, lfs = opts.lfs, books_dir = opts.books_dir, cache = cache,
            classify = opts.classify or function(path) return Lib.classify(path, opts.archiver) end,
            stale = opts.stale or function(path) return Lib.is_stale(path, opts.archiver) end,
            logger = opts.logger,
            find_source = opts.find_source or function(path) return Redirect.find_source(path, opts.library_roots, opts.lfs, gone) end })
        if cache.__changed then pcall(Redirect.save_cache, opts.root, cache) end
        if not ok or d.action == "pass" then return plain() end
        local function open_prepared() return original(self, d.path or d.dst, nil, seamless, nil, after_open_callback) end
        if d.action == "open" then return open_prepared() end
        if preparing then return end                                   -- a second tap while it is being prepared
        preparing = true
        opts.Env.with_progress("Preparing the book…\nThis happens once.", function(progress)
            opts.lfs.mkdir(opts.root)
            opts.lfs.mkdir(opts.books_dir)
            local stats, why = (opts.prepare or Lib.prepare)(d.src, d.dst, opts.archiver, nil, progress)
            preparing = false
            if not stats then
                opts.UIManager:show(opts.InfoMessage:new{ text = "Could not prepare this book: " .. tostring(why) .. "\nOpening it as it is." })
                return plain()
            end
            return open_prepared()
        end)
    end
    return true
end

return Redirect

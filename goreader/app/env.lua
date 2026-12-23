--[[
    goreader/app/env.lua - the device side of things: network, storage, errors.
    Only used inside KOReader; the logic it feeds is tested elsewhere.
--]]

local UIManager   = require("ui/uimanager")
local InfoMessage = require("ui/widget/infomessage")
local logger      = require("logger")

local Env = {}

-- All of GOReader's files (saved games, books, settings, the engine) live in a hidden folder, so KOReader and
-- the Kobo do not list them. Games copied over USB go into the visible drop box, which is emptied into games/.
local Paths = require("goreader.services.paths")
Env.ROOT = Paths.under("/.goreader")             -- /mnt/onboard/.goreader on a Kobo; under KOReader's home folder elsewhere
Env.OLD_ROOT = Paths.under("/GOReader")
Env.DROP_BOX = Env.OLD_ROOT .. "/import"

-- Run fn; a Lua error becomes a message on screen (and in the log), not a crash
function Env.safe(what, fn, ...)
    local ok, err = xpcall(fn, function(e) return debug.traceback(tostring(e), 2) end, ...)
    if not ok then
        logger.err("GOReader " .. what .. ":", err)
        UIManager:show(InfoMessage:new{ text = "GOReader error in " .. what .. ":\n" .. tostring(err):match("^[^\n]*") })
    end
    return ok
end

function Env.log(level, text)
    if level == "warn" then logger.warn("GOReader:", text)
    elseif level == "error" then logger.err("GOReader:", text)
    else logger.info("GOReader:", text) end
end

-- Text of a GET request, or nil + reason
function Env.http_get(url)
    local http       = require("socket.http")
    local socket     = require("socket")
    local socketutil = require("socketutil")
    local ltn12      = require("ltn12")
    local sink = {}
    socketutil:set_timeout(15, 30)
    local code, _, status = socket.skip(1, http.request{
        url = url, method = "GET", headers = { ["User-Agent"] = "GOReader/0.1" },
        sink = ltn12.sink.table(sink),
    })
    socketutil:reset_timeout()
    if code ~= 200 then return nil, "HTTP " .. tostring(code or status or "error") end
    return table.concat(sink)
end

-- Everything the OGS session needs from the device
function Env.ogs_env()
    local socket = require("socket")
    local WS = require("goreader.services.websocket")
    return {
        http_get = Env.http_get,
        connect = function(host, port) return WS.koreader_socket(host, port, 15) end,
        sleep = socket.sleep,
        now_ms = function() return math.floor(socket.gettime() * 1000) end,
        log = Env.log,
    }
end

-- Make sure Wi-Fi is up, then run fn (KOReader asks the user if it is off)
function Env.when_online(fn)
    local ok, NetworkMgr = pcall(require, "ui/network/manager")
    if ok and NetworkMgr and NetworkMgr.runWhenOnline then
        NetworkMgr:runWhenOnline(function() Env.safe("network", fn) end)
    else
        Env.safe("network", fn)
    end
end

-- Is there a connection now? (false when KOReader cannot say)
function Env.is_online()
    local ok, NetworkMgr = pcall(require, "ui/network/manager")
    if not (ok and NetworkMgr and NetworkMgr.isOnline) then return false end
    local called, online = pcall(NetworkMgr.isOnline, NetworkMgr)
    return called and online == true
end

--[[ Show a working message, then run fn on the next tick so the message paints first. fn is given a function, progress(done, total), to call as
     the work goes on: the message then becomes a box with a bar and a percentage (redrawn at most every half second and every 5 per
     cent, since each redraw costs on e-ink). A job that never calls it just keeps the message. ]]
function Env.with_progress(text, fn)
    local shown = InfoMessage:new{ text = text }
    UIManager:show(shown)
    local box
    local last_pct, last_at = -100, -1
    local function progress(done, total)
        if not total or total <= 0 then return end
        local pct = math.floor(100 * done / total)
        local now = (Env.clock or os.clock)()
        if pct < 100 and (pct - last_pct < 5 or now - last_at < 0.5) then return end
        last_pct, last_at = pct, now
        if not box then
            box = require("goreader.ui.progressbox"):new{ text = text }
            UIManager:close(shown)
            shown = box
            UIManager:show(box)
        end
        box:set(done / total)
    end
    UIManager:scheduleIn(0.2, function()
        Env.safe(text, function()
            local ok, err = xpcall(function() return fn(progress) end, function(e) return debug.traceback(tostring(e), 2) end)
            UIManager:close(shown)
            if not ok then error(err, 0) end
        end)
    end)
end

--[[ A job of `count` steps (step(i)) that the reader can walk away from: the message stays up while it runs, and between steps that take
     time KOReader gets a turn, so taps are handled (a slow download no longer locks the screen). cancelled() is asked before every step and
     before done(): when it says yes, the job stops and nothing more is shown. Quick steps run together, without the pause. ]]
Env.STEP_SLICE = 0.3       -- seconds of work before handing back to KOReader

local function wall_clock()
    if Env.wall then return Env.wall() end
    local ok, socket = pcall(require, "socket")
    if ok and type(socket) == "table" and socket.gettime then return socket.gettime() end
    return os.time()
end

function Env.with_steps(text, count, step, done, cancelled)
    local shown = InfoMessage:new{ text = text }
    UIManager:show(shown)
    local i = 0
    local function tick()
        local started = wall_clock()
        while true do
            if cancelled and cancelled() then UIManager:close(shown); return end
            if i >= count then break end
            i = i + 1
            Env.safe(text, function() step(i) end)
            if i < count and wall_clock() - started >= Env.STEP_SLICE then
                UIManager:scheduleIn(0.1, function() Env.safe(text, tick) end)
                return
            end
        end
        UIManager:close(shown)
        done()
    end
    UIManager:scheduleIn(0.2, function() Env.safe(text, tick) end)
end

function Env.show_text(title, text, on_close)
    local ok, TextViewer = pcall(require, "ui/widget/textviewer")
    if ok and TextViewer then
        UIManager:show(TextViewer:new{ title = title, text = text, justified = false, close_callback = on_close })
    else
        UIManager:show(InfoMessage:new{ text = text })
    end
end

--[[ A text box with Cancel / OK. cb(text) on OK, cb(nil) on cancel.
     multiline = true allows new lines (notes). ]]
function Env.text_dialog(title, initial, ok_label, cb, multiline)
    local InputDialog = require("ui/widget/inputdialog")
    local dlg
    dlg = InputDialog:new{
        title = title, input = initial or "", input_type = "text", allow_newline = multiline and true or false,
        buttons = {{
            { text = "Cancel", callback = function() UIManager:close(dlg); cb(nil) end },
            { text = ok_label or "OK", is_enter_default = not multiline, callback = function()
                local t = dlg:getInputText() or ""
                UIManager:close(dlg); cb(t) end },
        }},
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

--[[ A message window: the last lines of the conversation above, a keyboard and a box to type in.
     cb(text) on the send button, cb(nil) on Cancel. `history` is the whole conversation (a "Read all"
     button shows it in full when it is longer than the few lines shown). ]]
function Env.write_message(title, history, ok_label, cb)
    local InputDialog = require("ui/widget/inputdialog")
    history = history or ""
    local lines = {}
    for l in (history .. "\n"):gmatch("([^\n]*)\n") do if l ~= "" then lines[#lines + 1] = l end end
    local shown = {}
    for i = math.max(1, #lines - 5), #lines do shown[#shown + 1] = lines[i] end
    local description = #lines == 0 and "No messages yet." or table.concat(shown, "\n")
    local dlg
    local buttons = { { text = "Cancel", callback = function() UIManager:close(dlg); cb(nil) end } }
    if #lines > #shown then
        buttons[#buttons + 1] = { text = "Read all", callback = function() Env.show_text(title, history) end }
    end
    buttons[#buttons + 1] = { text = ok_label or "Send", is_enter_default = false, callback = function()
        local t = dlg:getInputText() or ""
        UIManager:close(dlg); cb(t) end }
    dlg = InputDialog:new{ title = title, description = description, input = "", input_type = "text",
        allow_newline = true, buttons = { buttons } }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

-- The games-per-page choice of a thumbnail grid (1, 2, 4, 6 or 9; `counts` for others), kept in the setting `key`;
-- `again` shows the grid afresh
function Env.choose_grid_view(key, again, counts)
    local s = Env.settings()
    local now = s:get(key)
    local choices = {}
    for _, n in ipairs(counts or { 1, 2, 4, 6, 9 }) do
        choices[#choices + 1] = { n, (n == now and "● " or "") .. n .. (n == 1 and " game per page" or " games per page") }
    end
    Env.choice_dialog("View: games per page", choices, function(n)
        if n and n ~= now then s:set(key, n); s:save() end
        again()
    end, again)
end

-- Is Wi-Fi on? And switch it (KOReader shows its own "Turning Wi-Fi on" message)
function Env.wifi_on()
    local ok, on = pcall(function() return require("ui/network/manager"):isWifiOn() end)
    return ok and on and true or false
end

function Env.toggle_wifi(done)
    local NetworkMgr = require("ui/network/manager")
    if NetworkMgr:isWifiOn() then NetworkMgr:toggleWifiOff(done) else NetworkMgr:toggleWifiOn(done) end
end

-- A choice of how many rows a list shows on a page, kept in the setting `key`
function Env.choose_count(key, title, counts, again)
    local s = Env.settings()
    local now = s:get(key)
    local choices = {}
    for _, n in ipairs(counts) do choices[#choices + 1] = { n, (n == now and "● " or "") .. n .. " rows" } end
    Env.choice_dialog(title, choices, function(n)
        if n and n ~= now then s:set(key, n); s:save() end
        again()
    end, again)
end

-- A dialog with one button per choice: choices = { {id, label}, ... }; cb(id).
-- on_cancel, when given, runs if the dialog is dismissed by tapping outside it.
function Env.choice_dialog(title, choices, cb, on_cancel)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    local buttons = {}
    for _, c in ipairs(choices) do
        buttons[#buttons + 1] = { { text = c[2], callback = function() UIManager:close(dialog); cb(c[1]) end } }
    end
    dialog = ButtonDialog:new{ title = title, buttons = buttons,
        tap_close_callback = on_cancel and function() on_cancel() end or nil }
    UIManager:show(dialog)
end

--[[ The Wi-Fi network list, without having to know KOReader's long-press trick:
     switches Wi-Fi on if needed, scans, and shows the list. Tap another network
     to move to it, tap "disconnect" on the current one, tap "edit" on a saved one
     to forget it or change its password. ]]
function Env.show_wifi_networks()
    local NetworkMgr = require("ui/network/manager")
    if not NetworkMgr:isWifiOn() then
        -- the same as pressing and holding "Wi-Fi connection": turns Wi-Fi on, then shows the list
        NetworkMgr:toggleWifiOn(nil, true, true)
        return
    end
    local info = InfoMessage:new{ text = "Scanning for networks…" }
    UIManager:show(info)
    UIManager:forceRePaint()
    local list, err = NetworkMgr:getNetworkList()
    if list ~= nil and #list == 0 then list, err = NetworkMgr:getNetworkList() end   -- the first scan is sometimes empty
    UIManager:close(info)
    if list == nil then
        UIManager:show(InfoMessage:new{ text = "Could not scan for networks:\n" .. tostring(err) })
        return
    end
    if #list == 0 then
        UIManager:show(InfoMessage:new{ text = "No Wi-Fi networks found.\nTurn Wi-Fi off and on again, or move closer to the router." })
        return
    end
    UIManager:show(require("ui/widget/networksetting"):new{ network_list = list })
end

--[[ "Full screen refresh every N moves" for OGS games (a setting, 0 to 100): moves normally refresh
     only what changed; every Nth one is a full flashing refresh to clear ghosting.
     1 = every move, 0 = never (except when a game loads or changes phase). ]]
function Env.set_refresh_every()
    local s = Env.settings()
    local current = s:get("view.ogs_refresh_every")
    Env.text_dialog("Full refresh every how many moves?\n(1 = every move, 0 = never)", tostring(current), "Save", function(text)
        if text == nil then return end
        local n = tonumber((text:gsub("%s+", "")))
        if not n or n ~= math.floor(n) or n < 0 or n > 100 then
            Env.info("Enter a whole number from 0 to 100.")
            return
        end
        s:set("view.ogs_refresh_every", n); s:save()
        Env.info(n == 0 and "Moves will not do a full refresh." or (n == 1 and "Every move will do a full refresh."
            or ("A full refresh every " .. n .. " moves.")), 3)
    end)
end

--[[ "OGS button activation pause during live game": how long the buttons are ignored after the server
     has sent your move back (0 = off, up to 5 seconds, in half seconds). A small dialog that steps the
     value and shows it again, so a few presses reach the number wanted. ]]
Env.PAUSE_DEFAULT = 1

function Env.pause_text(v)
    if v == 0 then return "off" end
    if v == 1 then return "1 second" end
    return (v == math.floor(v) and string.format("%d", v) or string.format("%.1f", v)) .. " seconds"
end

function Env.set_button_pause()
    local s = Env.settings()
    local function show()
        local v = s:get("view.ogs_button_pause")
        Env.choice_dialog("OGS button activation pause during live game:\n" .. Env.pause_text(v), {
            { "less", "Shorter  (- 0.5 s)" }, { "more", "Longer  (+ 0.5 s)" },
            { "off", "Off" }, { "default", "Back to " .. Env.pause_text(Env.PAUSE_DEFAULT) }, { "done", "Done" },
        }, function(choice)
            local n = v
            if choice == "less" then n = math.max(0, v - 0.5)
            elseif choice == "more" then n = math.min(5, v + 0.5)
            elseif choice == "off" then n = 0
            elseif choice == "default" then n = Env.PAUSE_DEFAULT
            else return end
            s:set("view.ogs_button_pause", n); s:save()
            show()
        end)
    end
    show()
end

-- Settings > Keep awake: stay awake (and online) while a live OGS game is on screen
function Env.keep_awake_on() return Env.settings():get("ogs.keep_awake") ~= false end

function Env.set_keep_awake()
    local s = Env.settings()
    Env.choice_dialog("Keep awake during OGS games\nNow: " .. (Env.keep_awake_on() and "ON" or "OFF")
        .. "\nOn stops the reader going to sleep (and losing Wi-Fi) while a live game is open.\nIt sleeps as usual once you leave the game.", {
        { "on", "On" }, { "off", "Off" }, { "cancel", "Cancel" } }, function(choice)
        if choice ~= "on" and choice ~= "off" then return end
        s:set("ogs.keep_awake", choice == "on"); s:save()
        Env.info("Keep awake is " .. (choice == "on" and "on" or "off") .. ".", 2)
    end)
end

--[[ Optional parts of GOReader. Off until turned on here; when off they are not shown anywhere
     (home tiles, KOReader menu). `Env.FEATURES` lists them in the order shown. ]]
Env.FEATURES = {
    { key = "features.joseki", label = "Joseki dictionary", note = "experimental beta feature" },
    { key = "features.dgs",    label = "Dragon Go Server" },
}

function Env.feature_on(key)
    local ok, s = pcall(Env.settings)
    return ok and s and s:get(key) == true or false
end

function Env.feature_text(f)
    return f.label .. (f.note and ("  (" .. f.note .. ")") or "") .. ":  " .. (Env.feature_on(f.key) and "ON" or "OFF")
end

function Env.set_features()
    local s = Env.settings()
    local function show()
        local choices = {}
        for i, f in ipairs(Env.FEATURES) do choices[#choices + 1] = { "f" .. i, Env.feature_text(f) } end
        choices[#choices + 1] = { "done", "Done" }
        Env.choice_dialog("Optional features\nTap one to turn it on or off. It then shows up on the home screen.", choices, function(id)
            local n = tonumber(id:match("^f(%d+)$"))
            local f = n and Env.FEATURES[n]
            if not f then return end
            s:set(f.key, not (s:get(f.key) == true)); s:save()
            show()
        end)
    end
    show()
end

--[[ Board coordinates (the letters and numbers along the edges) on every board except Go books:
     on by default. Off, the board grows a little into the space they took. ]]
-- Which reader this is and which screens to use (Settings "device.layout" can force one; "auto" decides from the device)
function Env.device_profile()
    local DeviceProfile = require("goreader.app.device_profile")
    local ok, choice = pcall(function() return Env.settings():get("device.layout") end)
    DeviceProfile.use_override(ok and choice or "auto")                  -- the screens ask DeviceProfile.current() themselves
    return DeviceProfile.current()
end

function Env.coordinates_on()
    local ok, s = pcall(Env.settings)
    if not ok or not s then return true end
    return s:get("view.coordinates") ~= false
end

function Env.set_coordinates()
    local s = Env.settings()
    local on = Env.coordinates_on()
    Env.choice_dialog("Board coordinates (A-T and 1-19 along the edges)\nNow: " .. (on and "ON" or "OFF")
        .. "\nOff gives the boards a little more room. Go books are not affected.", {
        { "on", "On" }, { "off", "Off" }, { "cancel", "Cancel" } }, function(choice)
        if choice ~= "on" and choice ~= "off" then return end
        s:set("view.coordinates", choice == "on"); s:save()
        Env.info("Board coordinates are " .. (choice == "on" and "on" or "off") .. ".", 2)
    end)
end

--[[ Go books open in GOReader (prepared, with live diagrams) whichever way they are opened: on by default. Off, an interactive
     Go book opened from the file browser or ZenOS opens like any other EPUB. ("Open with" always opens it the way you pick.) ]]
function Env.open_go_books_on()
    local ok, v = pcall(function() return Env.settings():get("books.open_in_goreader") end)
    return not ok or v ~= false          -- on unless switched off; any trouble reading it leaves it on
end

function Env.set_open_go_books()
    local s = Env.settings()
    local on = Env.open_go_books_on()
    Env.choice_dialog("Use GOReader for all Go Books\nNow: " .. (on and "ON" or "OFF")
        .. "\nOn: an interactive Go book opens in GOReader (with its live diagrams) from the file browser, ZenOS and the history too."
        .. "\nNotice: each book you open is checked once, by looking inside it for Go diagrams, and a Go book gets a prepared copy the first"
        .. " time. Those first opens can take longer; the answer is remembered. Your original is never changed, and game files (SGF) are not scanned.", {
        { "on", "On" }, { "off", "Off" }, { "cancel", "Cancel" } }, function(choice)
        if choice ~= "on" and choice ~= "off" then return end
        s:set("books.open_in_goreader", choice == "on"); s:save()
        Env.info("Go books " .. (choice == "on" and "open in GOReader." or "open like any other book."), 2)
    end)
end

--[[ Moving by a tap at the side of the board (the Elipsa: saved games and the replay diagrams of Go books): a light grey chevron at each side, a
     tap there steps one move. On to begin with; off gives the board that room back. ]]
function Env.side_move_on()
    local ok, v = pcall(function() return Env.settings():get("view.side_move") end)
    return not ok or v ~= false
end

function Env.set_side_move()
    local s = Env.settings()
    local on = Env.side_move_on()
    Env.choice_dialog("Board-side moves\nNow: " .. (on and "ON" or "OFF")
        .. "\nOn: a light grey chevron at each side of the board; a tap there steps one move back or forward."
        .. "\nOff: no chevrons, and the board is a little wider.", {
        { "on", "On" }, { "off", "Off" }, { "cancel", "Cancel" } }, function(choice)
        if choice ~= "on" and choice ~= "off" then return end
        s:set("view.side_move", choice == "on"); s:save()
        Env.info("Board-side moves are " .. (choice == "on" and "on." or "off."), 2)
    end)
end

--[[ The hot corner of a Go book (the Elipsa): a small Go board in one corner that opens GOReader's menu. On or off, and which corner
     (top right to begin with). The book that is open shows a change at once. ]]
function Env.set_hot_corner()
    local HotCorner = require("goreader.book.hotcorner")
    local s = Env.settings()
    local on = s:get("books.corner_on") ~= false
    local current = s:get("books.corner")
    local choices = {}
    for _, c in ipairs(HotCorner.CORNERS) do
        choices[#choices + 1] = { c, HotCorner.NAMES[c] .. ((on and c == current) and "  (now)" or "") }
    end
    choices[#choices + 1] = { "off", on and "Turn off" or "Turn off  (now)" }
    choices[#choices + 1] = { "cancel", "Cancel" }
    Env.choice_dialog("Go book corner\nNow: " .. (on and (HotCorner.NAMES[current] or "Top right") or "OFF")
        .. "\nA small Go board in that corner of a Go book. Tap it for GOReader's menu: Play, OGS, Settings and the rest,"
        .. " without closing the book.", choices, function(choice)
        if choice == "cancel" or choice == nil then return end
        if choice == "off" then
            s:set("books.corner_on", false)
        else
            s:set("books.corner", choice); s:set("books.corner_on", true)
        end
        s:save()
        UIManager:setDirty("all", "ui")                              -- the book under the dialog is drawn again, with or without the board
        Env.info(choice == "off" and "The Go book corner is off." or ("The Go book corner is " .. HotCorner.NAMES[choice]:lower() .. "."), 2)
    end)
end

-- Settings > Forget sign-ins: remove every saved name and password (Dragon Go Server and OGS)
function Env.forget_logins()
    Env.choice_dialog("Forget the saved sign-ins?\nThe Dragon Go Server and OGS names and passwords are removed from this reader.", {
        { "yes", "Forget them" }, { "no", "Keep them" } }, function(choice)
        if choice ~= "yes" then return end
        local s = Env.settings()
        s:forget_secrets()
        s:set("dgs.user", ""); s:set("ogs.user", ""); s:save()
        Env.info("Saved sign-ins removed.", 2)
    end)
end

function Env.info(text, timeout)
    UIManager:show(InfoMessage:new{ text = text, timeout = timeout })
end

-- Settings and saved sign-ins (never passwords for OGS; the DGS password is
-- kept in a hidden file in KOReader's settings folder because the DGS quick API needs it for every login)
--[[ Move the files of an older version (/mnt/onboard/GOReader) into the hidden folder, once. The whole
     folder is renamed; if the hidden folder already exists, only what is not there yet is moved. Then the
     visible drop box is made again. Returns true, or false + why.
     opts (for tests): lfs, rename ]]
function Env.migrate_root(opts)
    opts = opts or {}
    local lfs = opts.lfs or require("libs/libkoreader-lfs")
    local rename = opts.rename or os.rename
    local function is_dir(p) local a = lfs.attributes(p); return a ~= nil and a.mode == "directory" end
    local old, new = Env.OLD_ROOT, Env.ROOT
    local ok, why = true, nil
    if is_dir(old) and not is_dir(new) then
        local rok, rerr = rename(old, new)
        if not rok then ok, why = false, "could not move " .. old .. ": " .. tostring(rerr) end
    elseif is_dir(old) and is_dir(new) then
        local names = {}
        local dok, iter, state = pcall(lfs.dir, old)
        if dok then for name in iter, state do names[#names + 1] = name end end
        for _, name in ipairs(names) do
            if name ~= "." and name ~= ".." and name ~= "import" and not lfs.attributes(new .. "/" .. name) then
                local rok = rename(old .. "/" .. name, new .. "/" .. name)
                if not rok then ok, why = false, "could not move " .. name end
            end
        end
    end
    if not is_dir(old) then lfs.mkdir(old) end
    if not is_dir(Env.DROP_BOX) then lfs.mkdir(Env.DROP_BOX) end
    return ok, why
end

-- The game library (saved games, imports); folders dropped into over USB are checked too
function Env.storage()
    if Env._storage then return Env._storage end
    local lfs = require("libs/libkoreader-lfs")
    local Storage = require("goreader.services.storage")
    Env._storage = Storage.new{ root = Env.ROOT, fs = Storage.lfs_fs(lfs), extra_import_dirs = { Env.DROP_BOX } }
    return Env._storage
end

-- Where the saved sign-ins live: KOReader's own settings folder (hidden; not listed as a book or file),
-- or a hidden file in the GOReader folder when that is not available
function Env.secrets_path()
    local ok, DataStorage = pcall(require, "datastorage")
    if ok and DataStorage and DataStorage.getSettingsDir then
        local dir = DataStorage:getSettingsDir()
        if type(dir) == "string" and dir ~= "" then return dir .. "/goreader_secrets.json" end
    end
    return Env.ROOT .. "/.goreader_secrets.json"
end

function Env.settings()
    if Env._settings then return Env._settings end
    local Settings = require("goreader.services.settings")
    local storage = Env.storage()
    local s = Settings.new{ storage = storage, secrets_file = Env.secrets_path() }
    s:load()
    Env._settings = s
    return s
end

return Env

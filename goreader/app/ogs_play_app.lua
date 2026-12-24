--[[
    goreader/app/ogs_play_app.lua - play on OGS (online-go.com) with your own account.

        Play on OGS
            My games       your running games, the ones waiting for you first
            Find a game    quick match: pick a board size and speed, wait for an opponent
            Sign out       forget the saved name and password

    Every exit goes up one level: game -> My games -> this menu -> the home window.
    A move is always checked in the CONFIRM MOVE box before it is sent.
    The password is kept in a hidden file in KOReader's settings folder (like the Dragon Go Server one).
--]]

local UIManager  = require("ui/uimanager")
local Env        = require("goreader.app.env")
local Awake      = require("goreader.app.awake")
local Session    = require("goreader.app.ogs_session")
local Auth       = require("goreader.services.ogs_auth")
local Controller = require("goreader.ui.ogs_controller")
local Find       = require("goreader.ui.find_controller")
local GameScreen = require("goreader.ui.gamescreen")
local OGSGame    = require("goreader.core.ogsgame")

local AppBase = require("goreader.app.appbase")

local DeviceProfile = require("goreader.app.device_profile")

local App = {}
App.__index = App

function App.new(opts) return setmetatable({ home = opts and opts.home, exit = opts and opts.exit, session = nil, auth = nil }, App) end

-- Work started on the OGS page (signing in, loading) must not bring the page back once the reader has gone elsewhere
local generation = 0
function App.abandon() generation = generation + 1 end

App.go_home = AppBase.go_home

-- What "Find a game" offers: { label, size, speed }
App.MATCHES = {
    { label = "19x19, rapid",          size = "19x19", speed = "rapid" },
    { label = "19x19, normal",         size = "19x19", speed = "live" },
    { label = "19x19, correspondence", size = "19x19", speed = "correspondence" },
    { label = "13x13, rapid",          size = "13x13", speed = "rapid" },
    { label = "9x9, rapid",            size = "9x9",   speed = "rapid" },
    { label = "9x9, correspondence",   size = "9x9",   speed = "correspondence" },
}

App.ERRORS = {
    bad_credentials = "OGS did not accept that name and password.",
    missing_credentials = "Enter your OGS name and password.",
    unreachable = "Could not reach online-go.com. Check the Wi-Fi.",
    bad_json = "OGS sent something unreadable.",
    not_signed_in = "OGS says you are not signed in.",
    banned = "OGS says this account is banned.",
    sso = "This OGS account signs in with Google, Facebook or similar. Set a password on the OGS website first, then use it here.",
    refused = "OGS refused the sign-in.",
}

function App.error_text(code)
    code = tostring(code or "")
    if App.ERRORS[code] then return App.ERRORS[code] end
    if code:match("^http_") then return "OGS answered with an error (" .. code:gsub("^http_", "") .. ")." end
    return code
end

-- ---------------------------------------------------------------------------
-- Sign-in
-- ---------------------------------------------------------------------------

function App:saved_login()
    local s = Env.settings()
    local user, pass = s:get("ogs.user"), s:get_secret("ogs_password")
    if user ~= "" and pass and pass ~= "" then return user, pass end
end

function App:prompt_login(cb)
    local InputDialog = require("ui/widget/inputdialog")
    local s = Env.settings()
    local user_dlg, pass_dlg
    user_dlg = InputDialog:new{
        title = "OGS: your username", input = s:get("ogs.user"), input_type = "text",
        buttons = {{
            { text = "Cancel", callback = function() UIManager:close(user_dlg); cb(nil) end },
            { text = "Next", is_enter_default = true, callback = function()
                local user = (user_dlg:getInputText() or ""):match("^%s*(.-)%s*$")
                UIManager:close(user_dlg)
                pass_dlg = InputDialog:new{
                    title = "OGS: your password", input = "", input_type = "text", text_type = "password",
                    buttons = {{
                        { text = "Cancel", callback = function() UIManager:close(pass_dlg); cb(nil) end },
                        { text = "Sign in", is_enter_default = true, callback = function()
                            local pass = pass_dlg:getInputText() or ""
                            UIManager:close(pass_dlg)
                            cb(user, pass)
                        end },
                    }},
                }
                UIManager:show(pass_dlg)
                pass_dlg:onShowKeyboard()
            end },
        }},
    }
    UIManager:show(user_dlg)
    user_dlg:onShowKeyboard()
end

function App:forget_login()
    local s = Env.settings()
    s:set("ogs.user", ""); s:save(); s:set_secret("ogs_password", nil)
    self:disconnect()
    Env.info("OGS sign-in forgotten.", 2)
end

function App:disconnect()
    if self.session then self.session:close() end
    self.session, self.auth = nil, nil
end

--[[ A connected, signed-in session; cb(session) or cb(nil, reason).
     Asks for the name and password the first time (or when OGS refuses them). ]]
function App:with_session(cb, gone)
    if self.session and self.session:is_open() and self.auth then return cb(self.session) end
    local function go(user, pass, save)
        if not user then return cb(nil, "cancelled") end
        Env.when_online(function()
            if gone and gone() then return end                  -- Wi-Fi came up after the reader had gone elsewhere
            Env.with_progress("Signing in to OGS…", function()
                if gone and gone() then return end
                local env = Env.ogs_env()
                env.sign_in = function()
                    local a, err = Auth.sign_in{ transport = Auth.koreader_transport(), username = user, password = pass }
                    if a then self.auth = a end
                    return a, err
                end
                local s = Session.new(env)
                local ok, why = s:open()
                if not ok then
                    self.session, self.auth = nil, nil
                    if why == "bad_credentials" then
                        Env.info(App.error_text(why))
                        return self:prompt_login(function(u, p) go(u, p, true) end)
                    end
                    return cb(nil, App.error_text(why), s)
                end
                if save then
                    local st = Env.settings()
                    st:set("ogs.user", user); st:save(); st:set_secret("ogs_password", pass)
                end
                self.session = s
                cb(s)
            end)
        end)
    end
    local user, pass = self:saved_login()
    if user then go(user, pass, false) else self:prompt_login(function(u, p) go(u, p, true) end) end
end

-- ---------------------------------------------------------------------------
-- The menu
-- ---------------------------------------------------------------------------

function App:open(up)
    up = up or function() self:go_home() end
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    local function back_here() self:open(up) end
    local function pick(fn) return function() UIManager:close(dialog); Env.safe("play on ogs", fn) end end
    dialog = ButtonDialog:new{
        title = "Play on OGS",
        buttons = {
            { { text = "My games", callback = pick(function() self:my_games(back_here) end) } },
            { { text = "Find a game", callback = pick(function() self:choose_match(back_here) end) } },
            { { text = "Sign out", callback = pick(function() self:forget_login(); up() end) } },
            { { text = "Cancel", callback = function() UIManager:close(dialog); self:disconnect(); up() end } },
        },
    }
    UIManager:show(dialog)
end

-- ---------------------------------------------------------------------------
-- My games
-- ---------------------------------------------------------------------------

local function name_of(p)
    if type(p) ~= "table" then return "?" end
    local rank = p.rank and OGSGame.rank_text(p.rank) or ""
    return (p.username or "?") .. (rank ~= "" and (" (" .. rank .. ")") or "")
end

function App:my_games(up)
    up = up or function() self:go_home() end
    self:with_session(function(session, why, failed)
        if not session then
            if why ~= "cancelled" then
                Env.show_text("OGS", "Could not sign in: " .. tostring(why) .. (failed and ("\n\n" .. failed:report()) or ""), up)
            else up() end
            return
        end
        Env.with_progress("Loading your games…", function()
            local games, err = self.auth:overview()
            if not games and err == "not_signed_in" then
                self:disconnect()
                Env.info("Your OGS sign-in expired. Signing in again…", 2)
                return self:my_games(up)
            end
            if not games then Env.info("Could not load your games (" .. App.error_text(err) .. ")."); return up() end
            if #games == 0 then Env.info("You have no running games on OGS.\nUse Find a game to start one."); return up() end
            self:show_games(session, games, up)
        end)
    end)
end

function App:show_games(session, games, up)
    local Menu = require("ui/widget/menu")
    local me = self.auth.user and self.auth.user.id
    local items, waiting = {}, 0
    for _, g in ipairs(games) do
        local mine_black = g.black.id == me
        local opp = mine_black and g.white or g.black
        if g.my_turn then waiting = waiting + 1 end
        items[#items + 1] = {
            text = (g.my_turn and "● " or "   ") .. name_of(opp),
            mandatory = (g.width or "?") .. "x" .. (g.height or "?") .. (g.speed and ("  " .. g.speed) or "")
                .. (g.my_turn and "  your move" or "  waiting"),
            game = g, title = name_of(g.black) .. " vs " .. name_of(g.white),
        }
    end
    local menu
    menu = Menu:new{
        title = string.format("OGS  ·  %d to move", waiting), item_table = items, items_per_page = 12,
        covers_fullscreen = true, is_borderless = true, is_popout = false, title_multilines = true,
        onMenuSelect = function(_, item)
            UIManager:close(menu)
            self:play(session, item.game.id, item.title, function() self:my_games(up) end)
        end,
        close_callback = function() UIManager:close(menu); up() end,
    }
    UIManager:show(menu)
end

-- ---------------------------------------------------------------------------
-- Playing
-- ---------------------------------------------------------------------------

function App:play(session, game_id, title, up)
    up = up or function() self:go_home() end
    local ctl = Controller.new{
        session = session, game_id = game_id, title = title, show_text = Env.show_text,
        refresh_every = Env.settings():get("view.ogs_refresh_every"),
        quick_replies = Env.settings():get("ogs.quick_replies"),
        button_pause = Env.settings():get("view.ogs_button_pause"),
        save = function(name, sgf, path) local p, err = Env.storage():save_game(sgf, name, path); if p then return true, p end return nil, err end,
        choose = Env.choice_dialog,
        ask_text = function(t, initial, ok_label, cb) Env.text_dialog(t, initial, ok_label, cb, false) end,
    }
    ctl:open()
    local awake = Env.keep_awake_on() and Awake.start() or nil
    local screen = GameScreen:new{ controller = ctl, section = self:section(false), home_action = self:home_action(),
        on_close = function() Awake.stop(awake); up() end }
    ctl.on_change = function() screen:update() end
    UIManager:show(screen)
    UIManager:setDirty(nil, "full")
    return screen
end

-- ---------------------------------------------------------------------------
-- The OGS page (the large layout): your running games as boards, and the OGS menu
-- ---------------------------------------------------------------------------

-- What an OGS page passes as its `section` (ui/topbar.lua). `on_page`: it is the page of games itself
function App:section(on_page)
    if not DeviceProfile.large() then return nil end
    return {
        layer = function() return self:menu_layer(on_page) end,
        connected = on_page and function() self:load_home() end or nil,      -- Wi-Fi was switched on from the page
    }
end

--[[ The Home icon on any OGS page leaves GOReader altogether, for KOReader's own main page, as on a DGS page (Back still reaches
     GOReader's home). ]]
function App:home_action()
    if not DeviceProfile.large() then return nil end
    self.leave_home = self.leave_home or function()
        if not require("goreader.ui.topbar").close_pages() then return end
        App.abandon()
        if self.exit then self.exit() else self:go_home() end
    end
    return self.leave_home
end

function App:menu_layer(on_page)
    local function refresh() if on_page then self:load_home() end end       -- after a game: the boards as they are now
    local function nothing() end
    local function tile(label, glyph, icon, run) return { label = label, glyph = glyph, icon = icon, stay = true, run = run } end
    local signed_in = self:saved_login() ~= nil
    return {
        tile("Find a game", "plus", nil, function() self:choose_match(refresh, nothing) end),
        tile("Watch", nil, "eye", function() if self.watcher then self.watcher:choose_filter(nothing) end end),
        tile("Chat", nil, "chat", function() if self.watcher then self.watcher:listen_room(nil, nothing) end end),
        tile("Past games", "history", nil, function() self:past_games() end),
        tile(signed_in and "Sign out" or "Sign in", nil, "lock", function()
            if not signed_in then return self:load_home(true) end
            self:forget_login()
            if on_page then self:show_page({}, "signed_out") end
        end),
    }
end

-- The board of a running game as it stands, from the data OGS sent with the list
function App.board_of(data)
    local ok, board = pcall(function()
        local g = OGSGame.new()
        if not g:load(data) then return nil end
        return (require("goreader.app.dgs_app").thumbnail(g:to_sgf()))
    end)
    if ok then return board end
end

local EMPTY = {
    signed_out = "Watch and Chat are in the menu, top right.",
    offline = "Your games show here once you are connected.",
    loading = "Loading your games…",
    failed = "Your games could not be loaded.",
    ready = "No running games. Find one in the menu, top right.",
}
local BANNER = {
    signed_out = "Sign in to OGS to see your games",
    offline = "Not connected. Tap to connect",
    failed = "Tap to try again",
}

-- Put the page up (replacing the one showing). `state`: a key of EMPTY
function App:show_page(games, state)
    local GridScreen = require("goreader.ui.gridscreen")
    local me = self.auth and self.auth.user and self.auth.user.id
    local items, waiting = {}, 0
    for _, g in ipairs(games or {}) do
        local opp = (g.black.id == me) and g.white or g.black
        if g.my_turn then waiting = waiting + 1 end
        items[#items + 1] = {
            id = g.id, game = g, mine = g.my_turn and true or false, title = opp.username or "?",
            subtitle = (g.my_turn and "Your move" or "Waiting") .. (g.move_count and ("  \194\183  move " .. g.move_count) or ""),
            board = g.data and function() return App.board_of(g.data) end or nil,
        }
    end
    local screen
    screen = GridScreen:new{
        title = state == "ready" and string.format("OGS  \194\183  %d to move", waiting) or "OGS",
        items = items, empty_text = EMPTY[state],
        banner = BANNER[state] and { text = BANNER[state], on_tap = function() self:load_home(true) end } or nil,
        section = self:section(true), home_action = self:home_action(),
        per_page = Env.settings():get("ogs.per_page"), borders = false, checker = true,
        buttons = { { id = "reload", label = "Reload" }, { id = "view", label = "View" } },
        on_reload = function() self:load_home(true) end, stay_on_reload = true,
        on_view = function() Env.choose_grid_view("ogs.per_page", function() self:show_page(games, state) end) end,
        on_select = function(item) App.abandon(); self:open_from_page(item.game) end,
        on_close = function() App.abandon(); self.page = nil; if self.page_up then self.page_up() end end,
        on_leave = function() App.abandon() end,
    }
    local old = self.page
    self.page = screen
    UIManager:show(screen)
    if old and old ~= screen and not old.closed then old.closed = true; UIManager:close(old) end
    UIManager:setDirty(nil, "full")
    return screen
end

-- The OGS tile: the page at once, then your games if you are signed in and connected
function App:open_home(up)
    App.abandon()
    self.page_up = up or function() self:go_home() end
    if not self:saved_login() then return self:show_page({}, "signed_out") end
    if not Env.is_online() then return self:show_page({}, "offline") end
    self:show_page({}, "loading")
    self:load_home()
end

-- Sign in if need be (asking for the name and password; connecting), and load the running games onto the page
function App:load_home(again)
    App.abandon()
    local visit = generation
    local function gone() return generation ~= visit end
    self:with_session(function(session, why)
        if gone() then return end
        if not session then
            if why ~= "cancelled" then Env.info("Could not sign in: " .. tostring(why)) end
            return self:show_page({}, why == "cancelled" and (self:saved_login() and "failed" or "signed_out") or "failed")
        end
        Env.with_progress("Loading your games…", function()
            if gone() then return end
            local games, err = self.auth:overview()
            if gone() then return end
            if not games and err == "not_signed_in" and again ~= "retried" then       -- the sign-in expired: once more
                self:disconnect()
                return self:load_home("retried")
            end
            if not games then
                Env.info("Could not load your games (" .. App.error_text(err) .. ").")
                return self:show_page({}, "failed")
            end
            self:show_page(games, "ready")
        end)
    end, gone)
end

-- A board was tapped (the page has closed): play it, and come back to the page
function App:open_from_page(g)
    local function back() self:show_page({}, "loading"); self:load_home() end
    self:with_session(function(session, why)
        if not session then
            if why ~= "cancelled" then Env.info("Could not sign in: " .. tostring(why)) end
            return back()
        end
        self:play(session, g.id, name_of(g.black) .. " vs " .. name_of(g.white), back)
    end)
end

-- ---------------------------------------------------------------------------
-- Past games
-- ---------------------------------------------------------------------------

-- "Resignation" and who lost, seen from your side: "Won by resignation"
function App.result_text(g)
    local mine = g.my_color
    local i_lost = (mine == "B" and g.black_lost) or (mine == "W" and g.white_lost)
    local they_lost = (mine == "B" and g.white_lost) or (mine == "W" and g.black_lost)
    local outcome = tostring(g.outcome or ""):lower()
    local text
    if i_lost and not they_lost then text = "Lost"
    elseif they_lost and not i_lost then text = "Won"
    elseif not mine and g.black_lost ~= g.white_lost then text = g.white_lost and "Black won" or "White won"
    else return outcome ~= "" and ("No winner (" .. outcome .. ")") or "No winner" end
    if outcome ~= "" then text = text .. " by " .. outcome:gsub(" points?$", "") end
    return g.annulled and (text .. " (annulled)") or text
end

function App:past_games()
    App.abandon()
    local visit = generation
    local function gone() return generation ~= visit end
    self:with_session(function(session, why)
        if gone() then return end
        if not session then
            if why ~= "cancelled" then Env.info("Could not sign in: " .. tostring(why)) end
            return
        end
        Env.with_progress("Loading your finished games…", function()
            if gone() then return end
            local games, err = self.auth:finished_games()
            if gone() then return end
            if not games then return Env.info("Could not load your finished games (" .. App.error_text(err) .. ").") end
            if #games == 0 then return Env.info("You have no finished games on OGS.") end
            self:show_past_games(games)
        end)
    end, gone)
end

function App:show_past_games(games)
    local items = {}
    for _, g in ipairs(games) do
        local opp = (g.my_color == "B" and g.white) or g.black
        local result = App.result_text(g)
        items[#items + 1] = {
            text = name_of(opp) .. "  \194\183  " .. result .. (g.width and ("  \194\183  " .. g.width .. "x" .. g.height) or ""),
            mandatory = tostring(g.ended or ""):sub(1, 10), action = { true },
            past = { id = g.id, opponent = opp.username or "opponent", result = result },
        }
    end
    local screen = require("goreader.ui.listscreen"):new{
        title = "OGS past games  (" .. #items .. ")", item_table = items,
        home_action = self:home_action(), section = self:section(false),
        onMenuSelect = function(_, item) if item.past then self:past_game(item.past) end end,
    }
    UIManager:show(screen)
    return screen
end

-- One finished game: look at it, or keep it in KIFU. A copy already kept (with your notes) is never written over
function App:past_game(row)
    Env.choice_dialog(row.opponent .. "  \194\183  " .. row.result, { { "view", "View" }, { "save", "Save to KIFU" }, { "cancel", "Cancel" } },
    function(choice)
        if choice ~= "view" and choice ~= "save" then return end
        Env.with_progress("Loading the game…", function()
            local storage = Env.storage()
            local path = storage.dirs.games .. "/ogs-" .. require("goreader.services.storage").sanitize(row.opponent, "opponent") .. "-" .. row.id .. ".sgf"
            local kept = storage:read(path)
            if choice == "save" and kept then return Env.info("This game is already in KIFU.", 3) end
            local sgf, err = kept, nil
            if not sgf then sgf, err = self.auth:game_sgf(row.id) end
            if not sgf then return Env.info("Could not load the game (" .. App.error_text(err) .. ").") end
            local function keep(text)
                storage:ensure()
                local ok, why = storage:write(path, text)
                if not ok then return nil, why end
                return path
            end
            if choice == "save" then
                local ok, why = keep(sgf)
                return Env.info(ok and "Saved to KIFU." or ("Could not save (" .. tostring(why) .. ")."), 3)
            end
            self:open_replay(row, sgf, keep)
        end)
    end)
end

-- A finished game, move by move. Notes you add are kept in KIFU
function App:open_replay(row, sgf, keep)
    local game = require("goreader.core.sgf").parse(sgf)
    if not game then return Env.info("This game could not be read.") end
    local model = require("goreader.ui.gamemodel").new{ game = game }
    model:go_to_start_position()
    local screen
    local ctl = require("goreader.ui.review_controller").new{
        model = model, title = row.opponent .. "  \194\183  replay", back_button = true, save = keep,
        edit_note = function(initial, cb) Env.text_dialog("Note for move " .. model:state().move_number, initial, "Save note", cb, true) end,
    }
    ctl.on_change = function() if screen then screen:update() end end
    screen = require("goreader.ui.reviewscreen"):new{ controller = ctl, home_action = self:home_action(), section = self:section(false),
        choose = function(title, choices, cb) Env.choice_dialog(title, choices, cb) end,
        show_text = function(title, text) Env.show_text(title, text) end }
    UIManager:show(screen)
    UIManager:setDirty(nil, "full")
    return screen
end

-- ---------------------------------------------------------------------------
-- Find a game
-- ---------------------------------------------------------------------------

function App:choose_match(up, cancel)
    up = up or function() self:go_home() end
    cancel = cancel or up
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    local buttons = {}
    for _, m in ipairs(App.MATCHES) do
        buttons[#buttons + 1] = { { text = m.label, callback = function()
            UIManager:close(dialog)
            Env.safe("find a game", function() self:find(m, up) end)
        end } }
    end
    buttons[#buttons + 1] = { { text = "Cancel", callback = function() UIManager:close(dialog); cancel() end } }
    dialog = ButtonDialog:new{ title = "Find a game", buttons = buttons }
    UIManager:show(dialog)
end

function App:find(match, up)
    self:with_session(function(session, why, failed)
        if not session then
            if why ~= "cancelled" then Env.show_text("OGS", "Could not sign in: " .. tostring(why), up) else up() end
            return
        end
        local prefs = session.ogs:automatch_prefs{ size = match.size, speed = match.speed }
        local screen
        local ctl = Find.new{
            session = session, prefs = prefs, label = match.label, correspondence = match.speed == "correspondence",
            on_found = function(game_id)
                UIManager:scheduleIn(0.1, function()
                    Env.safe("open game", function()
                        screen:close()
                        self:play(session, game_id, match.label, up)
                    end)
                end)
            end,
            leave = function() screen:close() end,
        }
        screen = GameScreen:new{ controller = ctl, section = self:section(false), home_action = self:home_action(),
            on_close = function() if not ctl.found then up() end end }
        ctl.on_change = function() screen:update() end
        UIManager:show(screen)
        UIManager:setDirty(nil, "full")
        ctl:begin()
    end)
end

return App

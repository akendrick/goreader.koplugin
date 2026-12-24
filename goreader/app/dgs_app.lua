--[[
    goreader/app/dgs_app.lua - Dragon Go Server in KOReader: sign in, your
    games (yours to move first), review a game, play your move behind a
    CONFIRM MOVE dialog.
--]]

local UIManager  = require("ui/uimanager")
local Env        = require("goreader.app.env")
local DGS        = require("goreader.services.dgs")
local DGSGame    = require("goreader.core.dgsgame")
local Controller = require("goreader.ui.dgs_controller")
local GameScreen = require("goreader.ui.gamescreen")
local SGF        = require("goreader.core.sgf")
local ReviewModel = require("goreader.ui.gamemodel")
local ReviewController = require("goreader.ui.review_controller")
local Storage    = require("goreader.services.storage")
local DgsStore   = require("goreader.core.dgs_store")
local PlayOut    = require("goreader.ui.playout_controller")
local Tryout     = require("goreader.core.tryout")
local Lines      = require("goreader.core.sgflines")
local DeviceProfile = require("goreader.app.device_profile")

local AppBase = require("goreader.app.appbase")

local App = {}
App.__index = App

-- The Elipsa's screens get the newer DGS controls (bold crosshair, submit & next game, view per page, ...)
local function large() return DeviceProfile.large() end

--[[ Whatever DGS is still doing when the reader goes elsewhere (waiting for Wi-Fi, signing in, loading or checking the games) must not bring
     its page back over the page they went to. Every move between pages gives this number a new value; late work was started under an older
     one and stops. It belongs to the module, not to one App: opening a book makes a new plugin, and the old one's late work has to stop too. ]]
local generation = 0

function App.new(opts) return setmetatable({ client = nil, home = opts and opts.home, exit = opts and opts.exit, pending_msgs = {} }, App) end

--[[ The Home icon on any DGS page leaves GOReader altogether, for KOReader's own main page (not GOReader's home, which Back reaches).
     Whatever DGS still has under way is dropped first. Given to each DGS screen as its home_action. ]]
function App:home_action()
    self.leave_to_main = self.leave_to_main or function()
        if not require("goreader.ui.topbar").close_pages() then return end        -- pages opened over one another by the menu
        self:_abandon()                                                             -- and whatever closing them started
        self:_drop_grid()
        if self.exit then self.exit() else self:go_home() end
    end
    return self.leave_to_main
end

-- Leaving anything returns to the GOReader home window
App.go_home = AppBase.go_home

-- ---------------------------------------------------------------------------
-- Sign-in
-- ---------------------------------------------------------------------------

function App:saved_login()
    local s = Env.settings()
    local user = s:get("dgs.user")
    local pass = s:get_secret("dgs_password")
    if user ~= "" and pass and pass ~= "" then return user, pass end
end

function App:prompt_login(cb)
    local InputDialog = require("ui/widget/inputdialog")
    local s = Env.settings()
    local user_dlg, pass_dlg
    user_dlg = InputDialog:new{
        title = "Dragon Go Server: username", input = s:get("dgs.user"), input_type = "text",
        buttons = {{
            { text = "Cancel", callback = function() UIManager:close(user_dlg); cb(nil) end },
            { text = "Next", is_enter_default = true, callback = function()
                local user = (user_dlg:getInputText() or ""):match("^%s*(.-)%s*$")
                UIManager:close(user_dlg)
                pass_dlg = InputDialog:new{
                    title = "Dragon Go Server: password", input = "", input_type = "text", text_type = "password",
                    buttons = {{
                        { text = "Cancel", callback = function() UIManager:close(pass_dlg); cb(nil) end },
                        { text = "Sign in", is_enter_default = true, callback = function()
                            local pass = pass_dlg:getInputText() or ""
                            UIManager:close(pass_dlg)
                            s:set("dgs.user", user); s:save()
                            s:set_secret("dgs_password", pass)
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
    s:set("dgs.user", ""); s:save(); s:set_secret("dgs_password", nil)
    self.client = nil
    Env.info("Dragon Go Server sign-in forgotten.", 2)
end

-- A signed-in client; cb(client) or cb(nil, reason)
function App:with_client(cb, gone)
    local function go(user, pass)
        if not user then return cb(nil, "cancelled") end
        Env.when_online(function()
            if gone and gone() then return end                  -- Wi-Fi came up after the reader had gone elsewhere
            Env.with_progress("Signing in to Dragon Go Server…", function()
                if gone and gone() then return end
                local client = DGS.new{ transport = DGS.koreader_transport(), log = Env.log }
                local ok, err = client:login(user, pass)
                if not ok then
                    if err == "bad_credentials" then
                        Env.info("Sign-in failed: check your username and password.")
                        return self:prompt_login(go)
                    end
                    return cb(nil, err)
                end
                client.password = pass
                self.client = client
                cb(client)
            end)
        end)
    end
    if self.client and self.client:is_logged_in() then return cb(self.client) end
    local user, pass = self:saved_login()
    if user then go(user, pass) else self:prompt_login(go) end
end

-- Call fn(client); if the session expired, sign in once more and retry
local function retrying(client, fn)
    local a, b = fn()
    if a == nil and b == "not_logged_in" then
        local user = Env.settings():get("dgs.user")
        local ok = client:login(user, client.password or "")
        if ok then return fn() end
    end
    return a, b
end

-- ---------------------------------------------------------------------------
-- Your games, kept in the Saved Games folder
-- ---------------------------------------------------------------------------

App.storage = AppBase.storage

function App:store()
    if not self._store then
        local tags = require("goreader.services.gametags").new(self:storage())     -- every game kept here gets the "dgs" tag
        self._store = DgsStore.new{ storage = self:storage(), tags = tags }
    end
    return self._store
end

--[[ The SGF of a game: the saved copy when it is at the move DGS says it is at, otherwise
     downloaded (and saved, with your notes carried over). `force` downloads regardless.
     If the download fails but an older saved copy exists, that is used (second result "stale"). ]]
function App:game_sgf(client, row, force)
    local gid, move_id, opp = row.game.id, row.game.move_id, row.opponent
    if client.offline then                                  -- no connection: the game as last saved, or nothing
        local text = self:store():read_local(opp, gid)
        if text then return text, "saved" end
        return nil, "not saved on this reader yet: connect to Wi-Fi to download it"
    end
    if not force then
        local text = self:store():lookup(gid, move_id, opp)
        if text then return text, "saved" end
    end
    local sgf, err = retrying(client, function() return client:download_sgf(gid) end)
    if not sgf then
        local old = self:store():read_local(opp, gid)
        if old then return old, "stale", err end
        return nil, err
    end
    local saved = self:store():record(gid, move_id, opp, sgf)
    return saved or sgf, "downloaded"
end

-- ---------------------------------------------------------------------------
-- Your games
-- ---------------------------------------------------------------------------

-- Did this request fail because there is no network (not because of the game itself)?
local function no_network(err)
    err = tostring(err or ""):lower()
    return (err:find("host or service", 1, true) or err:find("unreachable", 1, true) or err:find("timeout", 1, true) or err == "closed") and true or false
end

local function side_of(client, g)
    local me = (client.userid or ""):lower()
    local b = type(g.black) == "table" and (g.black.handle or ""):lower() or ""
    local w = type(g.white) == "table" and (g.white.handle or ""):lower() or ""
    if b == me then return "B", g.white end
    if w == me then return "W", g.black end
    return nil, g.white
end

-- The page of games that is up, if any: a reload keeps it showing until the new page is ready
function App:_drop_grid()
    local old = self.grid_screen
    self.grid_screen = nil
    if old and not old.closed then old.closed = true; UIManager:close(old); UIManager:setDirty(nil, "full") end
end

--[[ Your games. On the Elipsa they open at once from what was saved the last time (no connection needed: look at a game, play lines
     out), and then, if the reader is not online, ask whether to connect to bring them up to date; online, they are brought up to
     date straight away. The first time, with nothing saved yet, it signs in and loads them as before. The Forma always goes online. ]]
-- The reader has gone elsewhere (or started something new): late DGS work is dropped. Callable on the module too (App.abandon()).
function App.abandon() generation = generation + 1 end
function App:_abandon() App.abandon() end

function App:open(up)
    up = up or function() self:go_home() end
    self:_abandon()                                             -- a new visit
    local up_plain = up
    up = function() self:_abandon(); self:_drop_grid(); up_plain() end           -- leaving without a new page: the old one goes too
    if not large() then return self:open_online(up, false) end
    Env.safe("dgs tags", function() self:store():tag_existing() end)
    local games = self:store():load_games()
    if not games then
        if self:store():has_list() then return self:open_online(up, false) end          -- a list was kept and it is empty: ask DGS
        return self:first_open(up)
    end
    self.offline = true
    local ok, err = pcall(function() self:show_grid(self:_offline_client(), games, up) end)
    if not ok then
        Env.log("warn", "offline game grid failed: " .. tostring(err))
        self.offline = false
        return self:open_online(up, false)
    end
    self:offer_update(up)
end

--[[ The first time DGS is opened on this reader there is no list of games to show: say so, and ask about connecting. Not now leaves DGS
     (there is nothing to look at). After the first load the games are kept, and DGS opens from them with no connection. ]]
function App:first_open(up)
    Env.choice_dialog("Dragon Go Server\nThis is the first time DGS is opened on this reader, so your games have to be loaded before they"
        .. " can be viewed. After that they open without a connection.\nConnect to Wi-Fi and load them now?", {
        { "yes", "Connect and load" }, { "no", "Not now" } }, function(choice)
        if choice == "yes" then self:open_online(up, false) else up() end
    end, function() up() end)
end

-- What stands in for a signed-in client when there is no connection: it knows who you are, nothing more
function App:_offline_client()
    return { offline = true, userid = Env.settings():get("dgs.user") or "", is_logged_in = function() return false end }
end

-- Online already: bring the games up to date; not online: ask first (No leaves the games as they were saved)
function App:offer_update(up)
    local visit = generation
    if Env.is_online() then return self:open_online(up, true) end
    Env.choice_dialog("Dragon Go Server\nYou are not connected, so your games are shown as they were last saved. You can look at them"
        .. " and play lines out.\nConnect to Wi-Fi to bring them up to date?", {
        { "yes", "Connect" }, { "no", "Stay offline" } }, function(choice)
        if choice == "yes" and generation == visit then self:open_online(up, true) end        -- not if the reader has gone elsewhere
    end)
end

--[[ Sign in and load the running games from Dragon Go Server, then show them. `keep`: a page of games is already showing (the saved
     ones, or the ones before a reload): when something goes wrong it stays, with a message, instead of leaving DGS. ]]
function App:open_online(up, keep)
    up = up or function() self:go_home() end
    local fail = keep and function() end or up
    local visit = generation
    local function gone()                                                   -- the reader went elsewhere while this was under way
        if generation == visit then return false end
        Env.log("info", "DGS: a load finished or waited after the reader went elsewhere; dropped")
        return true
    end
    self:with_client(function(client, why)
        if gone() then return end
        if not client then
            if why ~= "cancelled" then Env.info("Could not sign in to Dragon Go Server (" .. tostring(why) .. ").") end
            fail()
            return
        end
        Env.with_progress("Loading your games…", function()
            local games, err = retrying(client, function() return client:running_games() end)
            if gone() then return end
            if not games then Env.info("Could not load your games (" .. tostring(err) .. ")."); fail(); return end
            Env.safe("keep the game list", function() self:store():save_games(games, client.userid) end)
            self:fetch_mail(client)                     -- invitations and results too (a failure only means no mail this time)
            if gone() then return end
            if #games == 0 then
                self.offline = false
                local Messages = require("goreader.app.dgs_messages")
                Env.info("You have no running games on Dragon Go Server.")
                if #Messages.pending(self.mail) > 0 then return self:show_mail(client, up, self.mail, up) end   -- an invitation may be waiting
                up()
                return
            end
            self.offline = false
            local ok, err = pcall(function() self:show_grid(client, games, up) end)
            if not ok then
                Env.log("warn", "game grid failed: " .. tostring(err))
                self:show_list(client, games, up)
            end
        end)
    end, gone)
end

--[[ MESSAGES: private messages, invitations and results (a resignation arrives as a result), see app/dgs_messages.lua ]]
function App:fetch_mail(client)
    self.mail = nil
    if not client.messages then return end
    local ok, list, err = pcall(function() return retrying(client, function() return client:messages() end) end)
    if ok and list then self.mail = list else Env.log("warn", "DGS messages not loaded: " .. tostring(ok and err or list)) end
    if self.mail then                                   -- what was marked as read here stays read, whatever DGS could do with it
        local ok_read, read = pcall(function() return self:store():mail_read() end)
        if ok_read then for _, m in ipairs(self.mail) do if read[m.id] then m.dismissed, m.new, m.need_reply = true, false, false end end end
    end
end

function App:show_mail(client, up, list, closed, changed)
    require("goreader.app.dgs_messages").show(self, client, list, {
        changed = changed or function() self:open_online(up, true) end,  -- a game accepted: your games, loaded again
        closed = closed,
    })
end

-- The bar above the games while something is waiting (nil when nothing is)
function App:mail_banner(client, up)
    local text = require("goreader.app.dgs_messages").banner_text(self.mail)
    if not text then return nil end
    return { text = text, on_tap = function() self:_abandon(); self:open_mail(client, up) end }
end

-- The Mail button: fetch and show
function App:open_mail(client, up, changed)
    local visit = generation
    Env.with_progress("Checking your messages…", function()
        if generation ~= visit then return end
        self:fetch_mail(client)
        if generation ~= visit then return end
        if not self.mail then return Env.info("Could not load your messages.") end
        self:show_mail(client, up, self.mail, function()               -- back on the games: the bar says what is still waiting
            local screen = self.grid_screen
            if screen and not screen.closed and screen.set_banner then screen:set_banner(self:mail_banner(client, up)) end
        end, changed)
    end)
end

-- ---------------------------------------------------------------------------
-- The DGS menu: the corner menu of every DGS page on the large layout (ui/topbar.lua, Sections)
-- ---------------------------------------------------------------------------

-- What a DGS page passes as its `section`. `on_grid`: it is the page of games itself
function App:section(on_grid)
    if not large() then return nil end
    return {
        layer = function() return self:menu_layer(on_grid) end,
        connected = function()                              -- Wi-Fi was switched on from the page
            self.offline = false
            if on_grid then self:open_online(self.grid_up, true) end
        end,
    }
end

-- A tile that needs DGS: connect and sign in first. The page showing stays underneath
function App:connected_to_do(fn)
    self:_abandon()
    local visit = generation
    local function gone() return generation ~= visit end
    Env.when_online(function()
        if gone() then return end
        self:with_client(function(client, why)
            if gone() then return end
            if not client then
                if why ~= "cancelled" then Env.info("Could not sign in to Dragon Go Server (" .. tostring(why) .. ").") end
                return
            end
            self.offline = false
            fn(client)
        end, gone)
    end)
end

function App:menu_layer(on_grid)
    local waiting = #require("goreader.app.dgs_messages").pending(self.mail)
    local up = self.grid_up or function() self:go_home() end
    -- a game was joined or accepted: the games page is loaded again (now, if it is showing; else on the way back to it)
    local function changed() if on_grid then self:open_online(up, true) end end
    local function tile(label, glyph, fn)
        return { label = label, glyph = glyph, stay = true, run = function() self:connected_to_do(fn) end }
    end
    return {
        tile(waiting > 0 and ("Mail (" .. waiting .. ")") or "Mail", "mail", function(client) self:open_mail(client, up, changed) end),
        tile("Past games", "history", function(client) self:past_games(client) end),
        tile("Add game", "plus", function(client) self:waiting_room(client, function() end, changed) end),
    }
end

-- ---------------------------------------------------------------------------
-- Past games: your finished games, newest first, to look at or to keep
-- ---------------------------------------------------------------------------

App.PAST_MAX = 300

-- "W+2.5" seen from your side: "Lost by 2.5"
function App.result_text(score, mine)
    score = tostring(score or "")
    if score == "" then return "Finished" end
    if score == "0" or score:lower():match("^jigo") or score:lower():match("^draw") then return "Jigo" end
    local winner, how = score:match("^([BbWw])%+(.*)$")
    if not winner then return score end
    winner = winner:upper()
    how = how:match("^[Rr]") and "resignation" or how:match("^[Tt]") and "time" or how:match("^[Ff]") and "forfeit" or how
    local head = (not mine and (winner == "B" and "Black won" or "White won")) or (winner == mine and "Won" or "Lost")
    return how == "" and head or (head .. " by " .. how)
end

function App:past_games(client)
    local visit = generation
    Env.with_progress("Loading your finished games…", function()
        if generation ~= visit then return end
        local games, off, more, failed = {}, 0, true, nil
        while more and off < App.PAST_MAX do
            local page, has_next = retrying(client, function() return client:finished_games(off) end)
            if not page then if off == 0 then failed = has_next end break end
            for _, g in ipairs(page) do games[#games + 1] = g end
            more, off = has_next and #page > 0, off + 100
        end
        if generation ~= visit then return end
        if failed then return Env.info("Could not load your finished games (" .. tostring(failed) .. ").") end
        if #games == 0 then return Env.info("You have no finished games on Dragon Go Server.") end
        self:show_past_games(client, games)
    end)
end

function App:show_past_games(client, games)
    table.sort(games, function(a, b) return tostring(a.ended or "") > tostring(b.ended or "") end)
    local items = {}
    for _, g in ipairs(games) do
        local mine, opp = side_of(client, g)
        local name = type(opp) == "table" and (opp.handle or opp.name) or "?"
        local result = App.result_text(g.score, mine)
        items[#items + 1] = {
            text = name .. "  \194\183  " .. result .. (g.size and ("  \194\183  " .. g.size .. "x" .. g.size) or ""),
            mandatory = tostring(g.ended or ""):sub(1, 10), action = { true },
            past = { game = g, my_color = mine, my_turn = false, finished = true, opponent = name, result = result },
        }
    end
    local ListScreen = require("goreader.ui.listscreen")
    local screen = ListScreen:new{
        title = "DGS past games  (" .. #items .. ")", item_table = items,
        home_action = self:home_action(), section = self:section(false),
        onMenuSelect = function(_, item) if item.past then self:past_game(client, item.past) end end,
        close_callback = function() end,                          -- the page underneath is still there
    }
    UIManager:show(screen)
    return screen
end

-- One finished game: look at it, or keep it in KIFU
function App:past_game(client, row)
    Env.choice_dialog(row.opponent .. "  \194\183  " .. row.result, { { "view", "View" }, { "save", "Save to KIFU" }, { "cancel", "Cancel" } },
    function(choice)
        if choice ~= "view" and choice ~= "save" then return end
        Env.with_progress("Loading the game…", function()
            local gid = row.game.id
            local kept = self:store():read_local(row.opponent, gid)
            local sgf, err = retrying(client, function() return client:download_sgf(gid) end)
            if sgf and (choice == "save" or kept) then            -- a copy kept from when it was running is brought to the end
                sgf = self:store():record(gid, "finished", row.opponent, sgf) or sgf
            end
            if choice == "save" then
                return Env.info(sgf and "Saved to KIFU." or ("Could not load the game (" .. tostring(err) .. ")."), 3)
            end
            sgf = sgf or kept
            if not sgf then return Env.info("Could not load the game (" .. tostring(err) .. ").") end
            self:open_replay(row, sgf, function() end, client)
        end)
    end)
end

-- Back from a game (or another page) to the games: the saved ones again when offline, else up to date
function App:reopen(up)
    if self.offline then
        local games = self:store():load_games()
        if games then return self:show_grid(self:_offline_client(), games, up) end
    end
    return self:open_online(up, true)
end

-- Your games as rows: the game, your colour, whether it is your move, the opponent's name
function App:build_rows(client, games)
    local rows, turn_count = {}, 0
    for _, g in ipairs(games) do
        local mine, opp = side_of(client, g)
        local my_turn = mine ~= nil and g.move_color == mine
        if my_turn then turn_count = turn_count + 1 end
        local name = type(opp) == "table" and (opp.handle or opp.name) or "?"
        rows[#rows + 1] = { game = g, my_color = mine, my_turn = my_turn, opponent = name,
                            text = (my_turn and "● " or "   ") .. name,
                            mandatory = my_turn and "your move" or "waiting" }
    end
    table.sort(rows, function(a, b)
        if a.my_turn ~= b.my_turn then return a.my_turn end
        return a.opponent:lower() < b.opponent:lower()
    end)
    self.waiting_rows = rows                       -- "submit & next game" walks these
    return rows, turn_count
end

-- The next game waiting for your move (other than `gid`), or nil
function App:next_waiting(gid)
    for _, r in ipairs(self.waiting_rows or {}) do
        if r.my_turn and r.game.id ~= gid then return r end
    end
end

-- The board of a downloaded game as it stands now: { size, board, last }, move number
local function thumbnail(sgf)
    local game = SGF.parse(sgf)
    if not game then return nil end
    local model = ReviewModel.new{ game = game }
    model:last()
    local st = model:state()
    return { size = st.size, board = st.board, last = st.last }, st.move_number
end
App.thumbnail = thumbnail

--[[ Download every running game (only those that changed since last time) and
     show their boards, as they stand now, as a page of thumbnails. ]]
function App:show_grid(client, games, up)
    up = up or function() self:go_home() end
    self.grid_up = up
    local GridScreen = require("goreader.ui.gridscreen")
    local rows, turn_count = self:build_rows(client, games)
    local force = self.reload_all
    self.reload_all = false
    local items = {}
    local dropped                                               -- set when a download finds there is no network after all
    local function build(i)                                     -- one game: its SGF (downloaded when it is stale) and its little board
        local row = rows[i]
        local sgf, how, err
        if dropped then                                         -- no network: the rest come from what was saved, without waiting for each to fail
            sgf = self:store():read_local(row.opponent, row.game.id)
        else
            sgf, how, err = self:game_sgf(client, row, force)
            if no_network(err) or (not sgf and no_network(how)) then dropped = true end
        end
        local board, number
        if sgf then board, number = thumbnail(sgf) end
        items[#items + 1] = {
            id = row.game.id, row = row, mine = row.my_turn, board = board,
            title = row.opponent,
            subtitle = (row.my_turn and "Your move" or "Waiting") .. (number and ("  ·  move " .. number) or "  ·  could not load"),
        }
    end
    -- the games are checked one at a time so that Back, Home and the menu keep working; a newer page, or the reader going elsewhere,
    -- stops this one
    self.build_no = (self.build_no or 0) + 1
    local mine, visit = self.build_no, generation
    local function stale()
        local old = generation ~= visit or self.build_no ~= mine
        if old then Env.log("info", "DGS: stopped checking games (the reader went elsewhere or a newer page started)") end
        return old
    end
    local function show()
        local screen
        local view = large() and {
            per_page = Env.settings():get("dgs.per_page"), borders = false, checker = true,
            buttons = { { id = "list", label = "List" }, { id = "reload", label = "Reload" }, { id = "view", label = "View" } },
            on_view = function() self:_abandon(); self:choose_view(function() self:show_grid(client, games, up) end) end,
        } or {}
        screen = GridScreen:new{
            home_action = self:home_action(),
            banner = (not client.offline) and self:mail_banner(client, up) or nil,
            per_page = view.per_page, borders = view.borders, checker = view.checker, buttons = view.buttons, on_view = view.on_view,
            title = string.format(large() and (client.offline and "DGS  ·  offline  ·  %d to move" or "DGS  ·  %d to move") or "Dragon Go Server  ·  %d to move", turn_count), items = items,
            on_select = function(item)
                self:_abandon()                                  -- a game is opening: nothing late may cover it
                Env.safe("open game", function() self:open_game(client, item.row, function() self:reopen(up) end) end)
            end,
            section = self:section(true),                                  -- the large layout: Mail, Past games, Add game in the menu
            header_button = (not large() and not client.offline) and "+" or nil,          -- joining a game needs a connection
            on_header = (not large() and not client.offline) and function()
                self:_abandon()
                self:waiting_room(client, function() self:show_grid(client, games, up) end,
                    function() self:open_online(up, true) end)           -- after joining: your games, loaded again
            end or nil,
            on_list = function() self:_abandon(); self:show_list(client, games, up) end,
            on_reload = function() self:_abandon(); self.reload_all = true; self:open_online(up, true) end,
            stay_on_reload = large(),                                 -- the Elipsa: DGS stays on the screen while it reloads
            on_close = up,
            on_leave = function() self:_abandon() end,                     -- Home or the menu: whatever is still loading is dropped
        }
        UIManager:show(screen)
        local old = self.grid_screen
        self.grid_screen = screen
        if old and old ~= screen and not old.closed then old.closed = true; UIManager:close(old) end      -- the reloaded page replaces the old one
        UIManager:setDirty(nil, "full")
    end
    Env.with_steps(string.format("Checking your %d games…", #rows), #rows, build, show, stale)
end

-- Games per page on the grid: 1, 2, 4, 6 or 9 (kept in the settings)
function App:choose_view(again) Env.choose_grid_view("dgs.per_page", again) end

function App:show_list(client, games, up)
    up = up or function() self:go_home() end
    local Menu = require("ui/widget/menu")
    local rows, turn_count = self:build_rows(client, games)
    local menu
    menu = Menu:new{
        title = string.format("Dragon Go Server  ·  %d to move", turn_count), item_table = rows,
        covers_fullscreen = true, is_borderless = true, is_popout = false, title_multilines = true,
        onMenuSelect = function(_, item)
            UIManager:close(menu)
            Env.safe("open game", function() self:open_game(client, item, function() self:reopen(up) end) end)
        end,
        close_callback = function() UIManager:close(menu); up() end,
    }
    UIManager:show(menu)
end

-- ---------------------------------------------------------------------------
-- Chat with your opponent
--   DGS has no separate chat in a game: a message goes with a move (shown as a comment on that move),
--   or you can send the player a private message. The conversation so far is the comments in the game.
-- ---------------------------------------------------------------------------

-- The comments on the moves of a game, as lines: "#12 White: nice move"
function App.chat_history(sgf_text)
    local game = sgf_text and SGF.parse(sgf_text)
    if not game then return "" end
    local lines = {}
    local node, n = game.root.children[1], 1
    while node do
        local c = node:get("C", "")
        if c ~= "" then
            local who = node.props.B and "Black" or (node.props.W and "White" or "")
            lines[#lines + 1] = "#" .. n .. (who ~= "" and (" " .. who) or "") .. ": " .. c:gsub("%s*\n%s*", " ")
        end
        node, n = node.children[1], n + 1
    end
    return table.concat(lines, "\n")
end

function App:chat(client, row, my_turn)
    local gid, opp = row.game.id, row.opponent or "your opponent"
    local history = App.chat_history(self:store():read_local(opp, gid))
    local pending = self.pending_msgs[gid]
    local title = "Message to " .. opp
    if pending then history = history .. (history ~= "" and "\n" or "") .. "(waiting to go with your next move) " .. pending end
    Env.write_message(title, history, "Next", function(text)
        if text == nil then return end
        text = text:match("^%s*(.-)%s*$")
        if text == "" then return end
        local choices = {}
        if my_turn then choices[#choices + 1] = { "move", "Send with my next move" } end
        choices[#choices + 1] = { "pm", "Send now as a private message" }
        choices[#choices + 1] = { "cancel", "Cancel" }
        Env.choice_dialog("\"" .. text .. "\"", choices, function(c)
            if c == "move" then
                self.pending_msgs[gid] = text
                Env.info("Your message will go with your next move.", 3)
            elseif c == "pm" then
                Env.with_progress("Sending the message…", function()
                    local ok, err = retrying(client, function() return client:send_message(opp, "Game #" .. gid, text) end)
                    Env.info(ok and "Message sent." or ("Could not send the message (" .. tostring(err) .. ")."), 3)
                end)
            end
        end)
    end)
end

-- ---------------------------------------------------------------------------
-- Open games (the waiting room): the "+" at the top of your games
-- ---------------------------------------------------------------------------

App.SORTS = {
    { "rank", "rank, strongest first" }, { "rank_weak", "rank, weakest first" },
    { "size", "board size" }, { "time", "time" }, { "name", "name" },
}

function App:waiting_room(client, back, after_join, order)
    local visit = generation
    Env.with_progress("Looking for open games…", function()
        if generation ~= visit then return end
        local offers, err = retrying(client, function() return client:waiting_room(true) end)
        if generation ~= visit then return end
        if not offers then Env.info("Could not load the open games (" .. tostring(err) .. ")."); return back() end
        if #offers == 0 then Env.info("There are no open games you can join right now."); return back() end
        self:show_offers(client, offers, back, order or "rank", after_join)
    end)
end

function App:show_offers(client, offers, back, order, after_join)
    local Menu = large() and require("goreader.ui.listscreen") or require("ui/widget/menu")
    DGS.sort_offers(offers, order)
    local label
    for _, sd in ipairs(App.SORTS) do if sd[1] == order then label = sd[2] end end
    local tap = large() and { true } or nil                           -- the large layout's list only taps rows with an action
    local items = { { text = "Sorted by " .. (label or order) .. "   (tap to change)", mandatory = "", sort = true, action = tap } }
    for _, o in ipairs(offers) do
        items[#items + 1] = { text = DGS.offer_line(o), offer = o, action = tap,
            mandatory = (o.rated and "rated" or "free") .. (o.handicap > 0 and ("  H" .. o.handicap) or "") }
    end
    local menu
    menu = Menu:new{
        title = "Open games  (" .. #offers .. ")", item_table = items, items_per_page = 12,
        home_action = large() and self:home_action() or nil, section = self:section(false),
        covers_fullscreen = true, is_borderless = true, is_popout = false, title_multilines = false,
        onMenuSelect = function(_, item)
            UIManager:close(menu)
            if item.sort then
                local nxt = App.SORTS[1][1]
                for i, sd in ipairs(App.SORTS) do if sd[1] == order then nxt = App.SORTS[i % #App.SORTS + 1][1] end end
                return self:show_offers(client, offers, back, nxt, after_join)
            end
            Env.safe("open game", function() self:offer_details(client, item.offer, function() self:show_offers(client, offers, back, order, after_join) end, after_join or back) end)
        end,
        close_callback = function() UIManager:close(menu); back() end,
    }
    UIManager:show(menu)
end

function App.offer_text(o)
    local lines = { DGS.offer_line(o) }
    lines[#lines + 1] = (o.rated and "Rated" or "Free") .. "  ·  handicap " .. o.handicap .. (o.komi and ("  ·  komi " .. tostring(o.komi)) or "")
        .. (o.ruleset and ("  ·  " .. tostring(o.ruleset):lower()) or "")
    if type(o.comment) == "string" and o.comment ~= "" then lines[#lines + 1] = "\"" .. o.comment .. "\"" end
    if not o.joinable then lines[#lines + 1] = "(DGS says you may not be able to join this one)" end
    return table.concat(lines, "\n")
end

--[[ One open game: the details and a Join button. `back_list` shows the list again; `after_join` is where
     you go once you have joined (your games, reloaded). ]]
function App:offer_details(client, offer, back_list, after_join)
    Env.choice_dialog(App.offer_text(offer), { { "join", "Join this game" }, { "back", "Back to the list" } }, function(c)
        if c ~= "join" then return back_list() end
        Env.with_progress("Joining the game…", function()
            local ok, err = retrying(client, function() return client:join_waiting_room(offer.id) end)
            if ok then
                self.reload_all = true
                Env.info("You joined the game with " .. tostring(offer.handle) .. ". It is in your games now.", 3)
                return after_join()
            end
            Env.info(DGS.JOIN_ERRORS[tostring(err)] or ("Could not join (" .. tostring(err) .. ")."))
            back_list()
        end)
    end)
end

-- ---------------------------------------------------------------------------
-- One game
-- ---------------------------------------------------------------------------

function App:open_game(client, row, back)
    back = back or function() self:go_home() end
    local gid = row.game.id
    Env.with_progress("Loading the game…", function()
        local sgf, err = self:game_sgf(client, row)
        if not sgf then Env.info("Could not load the game (" .. tostring(err) .. ")."); back(); return end
        -- Nothing for you to do here (or no connection to send a move with): open it as a replay of the game
        if not row.my_turn or client.offline then return self:open_replay(row, sgf, back, client) end
        local game, gerr = DGSGame.new{ sgf = sgf, my_color = row.my_color, gid = gid,
                                        move_id = row.game.move_id, opponent = row.opponent }
        if not game then Env.info("Cannot show this game: " .. tostring(gerr)); return end
        Env.safe("saved lines", function() self:load_lines(game) end)       -- their letters show on the board

        local screen
        local ctl = Controller.new{
            game = game,
            submit = function(p)
                local msg = self.pending_msgs[p.gid]                 -- a message written in Chat goes with the move
                local ok, err = retrying(client, function()
                    return client:submit_move(p.gid, p.move_id, p.col, p.row, p.size, msg)
                end)
                if ok then self.pending_msgs[p.gid] = nil; row.my_turn = false end
                return ok, err
            end,
            chat = function() self:chat(client, row, true) end,
            resign = function(p)
                local ok, err = retrying(client, function() return client:resign_game(p.gid, p.move_id) end)
                if ok then row.my_turn = false end
                return ok, err
            end,
            choose = function(title, choices, cb) Env.choice_dialog(title, choices, cb) end,
            cross_lines = large(),
            go_next = large() and function()
                local nxt = self:next_waiting(gid)
                if not nxt then
                    screen:close()                                     -- the last one: back to the games in progress, as closing the game does
                    return true
                end
                screen.on_close = nil                                  -- leaving for another game, not for the grid
                screen:close()
                Env.safe("open game", function() self:open_game(client, nxt, back) end)
                return true
            end or nil,
            pending_message = function() return self.pending_msgs[gid] end,
            refresh = function()
                local new_sgf = retrying(client, function() return client:download_sgf(gid) end)
                if not new_sgf then return nil, "download failed" end
                local move_id
                local list = retrying(client, function() return client:running_games() end)
                for _, g in ipairs(list or {}) do if g.id == gid then move_id = g.move_id end end
                if move_id ~= nil then new_sgf = self:store():record(gid, move_id, row.opponent, new_sgf) or new_sgf end
                return { sgf = new_sgf, move_id = move_id, my_color = row.my_color }
            end,
            schedule = function(fn) UIManager:scheduleIn(0.15, function() Env.safe("dragon go server", fn) end) end,
            after = function(seconds, fn) UIManager:scheduleIn(seconds, function() Env.safe("replay", fn) end) end,
            play_out = function(c) Env.safe("play out", function() self:play_out(c, row) end) end,
            tried = large() and function(g) return self:tried_points(g) end or nil,
        }
        ctl.on_change = function() if screen and not screen.closed then screen:update() end end
        screen = GameScreen:new{ controller = ctl, home_action = self:home_action(), section = self:section(false),
            on_close = function() back() end }
        UIManager:show(screen)
        UIManager:setDirty(nil, "full")
    end)
end

--[[ PLAY OUT: a temporary board started from this position (with the move you
     chose already played) for trying variations, notes and saving a new SGF.
     Nothing is sent to Dragon Go Server. Closing it returns to the choices. ]]
function App:play_out(dgs_ctl, row)
    if large() then return self:try_moves(dgs_ctl, row) end
    local game = dgs_ctl.game
    local staged = game:staged()
    local storage = Env.storage()
    local TreeView = require("goreader.ui.treeview")
    local po
    po = PlayOut.new{
        sgf = SGF.write(game.model.game),
        title = (row.opponent or "game") .. "  ·  play out",
        stage = staged and (staged.pass and { pass = true } or { col = staged.col, row = staged.row }) or nil,
        edit_note = function(initial, cb)
            Env.text_dialog("Note for move " .. po.model:state().move_number, initial, "Save note", cb, true)
        end,
        ask_name = function(default, cb) Env.text_dialog("Save as a new SGF: name", default, "Save", cb, false) end,
        save_new = function(name, text)
            storage:ensure()
            return storage:save_game(text, name)                  -- always a new file, never an overwrite
        end,
        show_tree = function(model, done) UIManager:show(TreeView:new{ model = model, on_close = done }) end,
        confirm_leave = function(cb)
            Env.choice_dialog("Leave the play-out?\nYour variations are not saved.", {
                { "keep", "Keep playing" }, { "save", "Save as a new SGF…" }, { "discard", "Discard and go back" } }, cb)
        end,
    }
    local screen
    screen = GameScreen:new{ controller = po, home_action = self:home_action(), on_close = function() dgs_ctl.on_change() end }
    po.on_change = function() screen:update() end
    po.close = function() screen:close() end
    UIManager:show(screen)
    UIManager:setDirty(nil, "full")
end

-- The lines tried are kept for as long as the game stays where it is (the same move of the same game)
local function tryout_key(game) return tostring(game.move_id) .. ":" .. game.model.game.current:move_number() end

function App:kept_tryout(game)
    local kept = self.tryouts and self.tryouts[game.gid]
    if kept and kept.key == tryout_key(game) then return kept.tryout end
end

-- The points tried, to letter on the game's own board
function App:tried_points(game)
    local t = self:kept_tryout(game)
    local out = {}
    for _, l in ipairs(t and t:lines() or {}) do
        if l.col then out[#out + 1] = { col = l.col, row = l.row, label = l.letter, color = l.color, grey = true } end
    end
    return out
end

-- Every line tried is kept in the game's own file under Saved games (always): bring the lines saved there for this position
-- into the tree (once)
function App:load_lines(game)
    if not game:at_latest() then return end
    local t = self:kept_tryout(game)
    if t and t.seeded then return end
    local saved = self:store():lines(game.opponent, game.gid, Lines.path(game.model.game.current))
    if not t then
        if #saved == 0 then return end
        t = Tryout.new{ sgf = SGF.write(game.model.game) }
        self.tryouts = self.tryouts or {}
        self.tryouts[game.gid] = { key = tryout_key(game), tryout = t }
    end
    t:adopt(saved)
    t.seeded = true
end

--[[ PLAY OUT in a game that is waiting for the opponent (the Elipsa): the same Try moves screen, to think ahead (their move and
     your answers). The lines go into the game's file like any others (they are always saved), and when the opponent
     has moved, a line that began with the move they played is still there, as a line to choose from. `on_back` is called when
     the screen is left. ]]
function App:think_ahead(row, sgf, on_back)
    local game, err = DGSGame.new{ sgf = sgf, my_color = row.my_color, gid = row.game.id, move_id = row.game.move_id, opponent = row.opponent }
    if not game then Env.info("Cannot show this game: " .. tostring(err)); return end
    Env.safe("saved lines", function() self:load_lines(game) end)
    self:try_moves({ game = game, on_change = on_back or function() end }, row, row.opponent or "the opponent")
end

--[[ PLAY OUT on the Elipsa: try moves from the position of the game, as many lines as you like, then choose one (which
     comes back to the game to be confirmed). Nothing is sent from there. ]]
function App:try_moves(dgs_ctl, row, waiting)
    local game = dgs_ctl.game
    local staged = game:staged()
    game:cancel()                                       -- the tree starts from the game as it is, without the stone
    self:load_lines(game)
    local tryout = self:kept_tryout(game)
    if not tryout then
        tryout = Tryout.new{ sgf = SGF.write(game.model.game) }
        self.tryouts = self.tryouts or {}
        self.tryouts[game.gid] = { key = tryout_key(game), tryout = tryout }
    end
    tryout:to_start()
    if staged then
        if staged.pass then tryout:pass() else tryout:play(staged.col, staged.row) end
    end
    dgs_ctl.phase = nil                                 -- the game goes back to waiting; the move is in the tree
    local storage = Env.storage()
    tryout.seeded = true
    local depth = #Lines.path(tryout.start) - 1
    -- every change to the lines goes into the game's file under Saved games, added to what is there (never a second copy)
    local autosave = function(text) return self:store():write_keeping_lines(game.opponent, game.gid, text, depth) end
    local screen = require("goreader.ui.tryoutscreen"):new{
        home_action = self:home_action(), section = self:section(false),
        tryout = tryout, title = "Try moves  \194\183  " .. (row.opponent or "game"), autosave = autosave,
        waiting = waiting,                              -- a game waiting for the opponent: think ahead, nothing to choose
        on_choose = (not waiting) and function(move)
            local ok
            if move.pass then ok = game:stage_pass() else ok = game:stage(move.col, move.row) end
            if ok then dgs_ctl.phase = "confirm" end
            dgs_ctl.on_change()
        end or nil,
        on_close = function() dgs_ctl.on_change() end,
        edit_note = function(initial, cb) Env.text_dialog("Note for this move", initial, "Save note", cb, true) end,
        ask_name = function(default, cb) Env.text_dialog("Name", default, "Save", cb, false) end,
        save_new = function(name, text)
            storage:ensure()
            return storage:save_game(text, name)
        end,
        choose = function(title, choices, cb) Env.choice_dialog(title, choices, cb) end,
    }
    UIManager:show(screen)
    UIManager:setDirty(nil, "full")
end

-- A game that is not waiting on you: replay it (opens on the latest move, or move 40 if it is finished)
function App:open_replay(row, sgf, back, client)
    back = back or function() self:go_home() end
    local game = SGF.parse(sgf)
    if not game then Env.info("This game could not be read."); return back() end
    local model = ReviewModel.new{ game = game }
    model:go_to_start_position()                  -- latest move, or move 40 for a finished game
    local screen
    local ctl = ReviewController.new{
        model = model, title = row.opponent .. "  ·  replay", back_button = large(),
        chat = (client and not client.offline) and function() self:chat(client, row, false) end or nil,
        edit_note = function(initial, cb)
            Env.text_dialog("Note for move " .. model:state().move_number, initial, "Save note", cb, true)
        end,
        -- a game waiting for the opponent: PLAY OUT to think ahead (the Elipsa)
        try_moves = (large() and not row.finished and row.game and row.game.id and (not row.my_turn or (client and client.offline))) and function()
            self:think_ahead(row, sgf, function() if screen and not screen.closed then screen:update() end end)
        end or nil,
        -- notes added to a replayed DGS game are kept in the saved-games library
        save = function(text)
            return self:store():write_keeping_lines(row.opponent, row.game.id, text)
        end,
    }
    ctl.on_change = function() if screen then screen:update() end end
    if large() then                                  -- the Elipsa: the same screen as Saved games (tree or commentary, one row of buttons)
        screen = require("goreader.ui.reviewscreen"):new{ controller = ctl, home_action = self:home_action(), section = self:section(false),
            on_close = function() back() end,
            choose = function(title, choices, cb) Env.choice_dialog(title, choices, cb) end,
            show_text = function(title, text) Env.show_text(title, text) end }
    else
        screen = GameScreen:new{ controller = ctl, home_action = self:home_action(), on_close = function() back() end }
    end
    UIManager:show(screen)
    UIManager:setDirty(nil, "full")
end

function App:menu_items()
    return {
        text = "Dragon Go Server",
        sub_item_table = {
            { text = "Your games", callback = function() Env.safe("dragon go server", function() self:open() end) end },
            { text = "Forget sign-in", callback = function() Env.safe("forget sign-in", function() self:forget_login() end) end },
        },
    }
end

return App

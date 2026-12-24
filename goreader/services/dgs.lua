--[[
    goreader/services/dgs.lua - Dragon Go Server client (quick API).

    Ported from GoBook with the HTTP layer injected so everything but the
    transport can be tested without a network:

        local dgs = DGS.new{ transport = DGS.koreader_transport() }
        local ok, err = dgs:login(user, pass)
        local games = dgs:running_games()
        local sgf   = dgs:download_sgf(games[1].id)
        dgs:submit_move(gid, move_id, col, row, size)

    transport(req) -> { code = 200, headers = { ["set-cookie"] = "..." }, body = "..." }
                      or nil, err
        req = { url = string, method = "GET", headers = { Cookie = ... } }

    Passwords: the quick API only accepts them in the query string, so they
    are percent-encoded, sent over HTTPS, and removed from every log line and
    error message (redact()). Nothing here stores them.

    Errors are short codes the UI can map to text: missing_credentials,
    bad_credentials, no_session_cookie, not_logged_in, http_<code>, bad_json,
    not_sgf, missing_args, bad_move, or DGS's own message.
--]]

local GTP  = require("goreader.engine.gtp")
local json = require("goreader.services.json")
local Cookies = require("goreader.services.cookies")

local DGS = {}
DGS.__index = DGS

DGS.BASE_URL = "https://www.dragongoserver.net"

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

function DGS.escape(s)
    return (tostring(s):gsub("[^%w%-_%.~]", function(c)
        return string.format("%%%02X", c:byte())
    end))
end

-- Remove credentials from a path before it can reach a log or message
function DGS.redact(s)
    s = tostring(s or "")
    s = s:gsub("([?&]passwd=)[^&%s]*", "%1REDACTED")
    s = s:gsub("([?&]userid=)[^&%s]*", "%1REDACTED")
    return s
end

local function cookie_header(jar)
    local parts = {}
    for name, value in pairs(jar) do parts[#parts + 1] = name .. "=" .. value end
    if #parts == 0 then return nil end
    table.sort(parts)
    return table.concat(parts, "; ")
end

--[[ One CSV line -> fields. Handles quoted fields with commas and "" escapes,
     and keeps empty fields (GoBook's %[^,]+ pattern dropped them, shifting
     every later column). ]]
function DGS.split_csv(line)
    local out, i, n = {}, 1, #line
    while i <= n + 1 do
        if line:sub(i, i) == '"' then
            local buf, j = {}, i + 1
            while j <= n do
                local c = line:sub(j, j)
                if c == '"' then
                    if line:sub(j + 1, j + 1) == '"' then buf[#buf + 1] = '"'; j = j + 2
                    else j = j + 1; break end
                else buf[#buf + 1] = c; j = j + 1 end
            end
            out[#out + 1] = table.concat(buf)
            if line:sub(j, j) == "," then i = j + 1 else break end
        else
            local j = line:find(",", i, true)
            if j then out[#out + 1] = line:sub(i, j - 1); i = j + 1
            else out[#out + 1] = line:sub(i); break end
        end
    end
    return out
end

--[[ quick_status.php?version=2 text -> list of games waiting for the user.
     The column names come from the "## G,..." header line. ]]
function DGS.parse_status(body)
    local games, cols = {}, nil
    for line in (body or ""):gmatch("[^\r\n]+") do
        if line:match("^##%s*G,") then
            cols = DGS.split_csv((line:gsub("^##%s*", "")))
        elseif cols and line:match("^G,") then
            local fields = DGS.split_csv(line)
            local raw = {}
            for i, name in ipairs(cols) do raw[name] = fields[i] end
            local id = raw.game_id
            if id and id ~= "" then
                games[#games + 1] = {
                    id = tonumber(id) or id,
                    opponent = raw.opponent_name or raw.opponent,
                    size = tonumber(raw.size), raw = raw,
                }
            end
        end
    end
    return games
end

--[[ Move label the quick API expects: lower-case column letter (no i) and
     the row counted from the BOTTOM, e.g. "q3"; or "pass".
     Not yet checked against the live server on the device. ]]
function DGS.move_label(col, row, size)
    if col == nil then return "pass" end
    if type(col) ~= "number" or type(row) ~= "number" or type(size) ~= "number"
       or col < 1 or col > size or row < 1 or row > size then
        return nil, "bad_move"
    end
    return (GTP.vertex(col, row, size):gsub("^%u", string.lower))
end

-- ---------------------------------------------------------------------------
-- Client
-- ---------------------------------------------------------------------------

--[[ opts: transport (required), base_url, log(level, message) ]]
function DGS.new(opts)
    assert(opts and opts.transport, "a transport is required")
    return setmetatable({
        transport = opts.transport,
        base_url  = opts.base_url or DGS.BASE_URL,
        log       = opts.log or function() end,
        jar       = {},
        userid    = nil,
    }, DGS)
end

function DGS:is_logged_in() return self.userid ~= nil end

function DGS:logout() self.jar, self.userid = {}, nil end

-- GET a path; returns body or nil, err
function DGS:get(path)
    local headers = {}
    local cookie = cookie_header(self.jar)
    if cookie then headers["Cookie"] = cookie end
    local res, err = self.transport{ url = self.base_url .. path, method = "GET", headers = headers }
    if not res then
        self.log("warn", "DGS request failed: " .. DGS.redact(err))
        return nil, "network: " .. DGS.redact(err)
    end
    if res.headers then Cookies.merge(self.jar, res.headers["set-cookie"]) end
    if res.code ~= 200 then
        self.log("warn", "DGS HTTP " .. tostring(res.code) .. " for " .. DGS.redact(path))
        return nil, "http_" .. tostring(res.code)
    end
    return res.body or ""
end

-- GET and decode a JSON reply, mapping DGS's error field to an error string
function DGS:get_json(path)
    if not self:is_logged_in() then return nil, "not_logged_in" end
    local body, err = self:get(path)
    if not body then return nil, err end
    local data = json.decode(body)
    if type(data) ~= "table" then
        self.log("warn", "DGS non-JSON reply: " .. body:gsub("%s+", " "):sub(1, 120))
        return nil, "bad_json"
    end
    if data.error and data.error ~= "" and data.error ~= json.null then
        local msg = tostring(data.error_msg or data.error)
        if msg:find("login", 1, true) or msg:find("not_logged", 1, true) then
            self.userid = nil                      -- session expired
            return nil, "not_logged_in"
        end
        return nil, msg
    end
    return data
end

function DGS:login(userid, passwd)
    if not userid or userid == "" or not passwd or passwd == "" then
        return nil, "missing_credentials"
    end
    self.jar, self.userid = {}, nil
    local path = "/login.php?quick_mode=1&userid=" .. DGS.escape(userid)
        .. "&passwd=" .. DGS.escape(passwd)
    local body, err = self:get(path)
    if not body then return nil, err end
    if body:match("wrong_password") or body:match("don't know anyone") then
        self.jar = {}
        return nil, "bad_credentials"
    end
    if not cookie_header(self.jar) then return nil, "no_session_cookie" end
    self.userid = userid
    return true
end

-- Games where it is the user's turn (quick_status). Not all running games.
function DGS:my_turn_games()
    if not self:is_logged_in() then return nil, "not_logged_in" end
    local body, err = self:get("/quick_status.php?version=2&order=0")
    if not body then return nil, err end
    return DGS.parse_status(body)
end

-- Every running game, whoever is to move
function DGS:running_games()
    local data, err = self:get_json(
        "/quick_do.php?obj=game&cmd=list&view=running&with=user_id&lstyle=json&limit=100")
    if not data then return nil, err end
    local games = {}
    for _, item in ipairs(data.list_result or {}) do
        games[#games + 1] = {
            id = item.id, move_id = item.move_id, move_color = item.move_color,
            game_action = item.game_action, status = item.status,
            black = item.black_user, white = item.white_user, raw = item,
        }
    end
    return games
end

--[[ Your finished games, 100 at a time from `off`. DGS gives no order for them, so the caller sorts. Returns the games
     { id, black, white, size, score, ended } and whether there are more, or nil + reason. ]]
function DGS:finished_games(off)
    local data, err = self:get_json(
        "/quick_do.php?obj=game&cmd=list&view=finished&with=user_id&lstyle=json&limit=100&off=" .. (off or 0))
    if not data then return nil, err end
    local games = {}
    for _, item in ipairs(data.list_result or {}) do
        if type(item) == "table" and item.id then
            games[#games + 1] = { id = item.id, black = item.black_user, white = item.white_user,
                                  size = item.size, score = item.score, ended = item.time_lastmove }
        end
    end
    return games, data.list_has_next == true or tonumber(data.list_has_next) == 1
end

function DGS:download_sgf(gid)
    if not self:is_logged_in() then return nil, "not_logged_in" end
    if not gid then return nil, "missing_gid" end
    local body, err = self:get("/sgf.php?gid=" .. DGS.escape(gid))
    if not body then return nil, err end
    -- DGS writes "( ;FF[4]": allow space between ( and ;
    if not body:match("^%s*%(%s*;") then
        self.log("warn", "DGS sgf not SGF: " .. body:gsub("%s+", " "):sub(1, 120))
        return nil, "not_sgf"
    end
    return body
end

--[[ Send a move. `col`/`row` are GOReader coordinates (row from the top);
     pass col=nil for a pass. `move_id` guards against a double submit. ]]
function DGS:submit_move(gid, move_id, col, row, size, msg)
    if not self:is_logged_in() then return nil, "not_logged_in" end
    if not gid or not move_id then return nil, "missing_args" end
    local label, why = DGS.move_label(col, row, size)
    if not label then return nil, why end
    local url = string.format("/quick_do.php?obj=game&cmd=move&gid=%s&move_id=%s&move=%s",
        DGS.escape(gid), DGS.escape(move_id), DGS.escape(label))
    if type(msg) == "string" and not msg:match("^%s*$") then url = url .. "&msg=" .. DGS.escape(msg) end
    local data, err = self:get_json(url)
    if not data then return nil, err end
    return true
end

--[[ Resign a game (the server's own command: quick_do.php?obj=game&cmd=resign; allowed whoever's turn it is). `move_id`
     guards against a stale screen. ]]
function DGS:resign_game(gid, move_id, msg)
    if not self:is_logged_in() then return nil, "not_logged_in" end
    if not gid or not move_id then return nil, "missing_args" end
    local url = string.format("/quick_do.php?obj=game&cmd=resign&gid=%s&move_id=%s", DGS.escape(gid), DGS.escape(move_id))
    if type(msg) == "string" and not msg:match("^%s*$") then url = url .. "&msg=" .. DGS.escape(msg) end
    local data, err = self:get_json(url)
    if not data then return nil, err end
    return true
end

-- ---------------------------------------------------------------------------
-- The waiting room: open games anyone may join
-- ---------------------------------------------------------------------------

--[[ Strength as a number for sorting, from a rating text such as "6 kyu (+5%)" or "6k (+5%)":
     dan is positive (3d = 3), kyu negative (6k = -6, one step below 1d = -1... so 1k = -1, 1d = 1).
     Returns strength, short text "6k (+5%)". Unreadable text sorts last. ]]
function DGS.rank_info(text)
    if type(text) ~= "string" then return -100, tostring(text or "?") end
    local n, kind = text:match("(%d+)%s*([kKdD])")
    local pct = text:match("%(([%+%-]?%d+%%?)%)")
    if not n then return -100, text end
    kind = kind:lower()
    local strength = (kind == "d") and tonumber(n) or -tonumber(n)
    local short = n .. kind .. (pct and (" (" .. (pct:find("%%") and pct or (pct .. "%")) .. ")") or "")
    return strength, short
end

-- Hours as DGS shows them: 24 -> "1d", 36 -> "36h"
local function hours_text(h)
    h = tonumber(h)
    if not h then return "?" end
    if h > 0 and h % 24 == 0 then return string.format("%dd", h / 24) end
    return string.format("%dh", h)
end

--[[ "J: 30d + 1d", "C: 14d + 15d / 8", "F: 30d + 1d": DGS's own text when it sends one, else built from the fields ]]
function DGS.time_text(item)
    if type(item.time_limit) == "string" and item.time_limit ~= "" then return item.time_limit end
    local mode = ({ JAP = "J", CAN = "C", FIS = "F" })[tostring(item.time_mode or "")] or "?"
    local t = mode .. ": " .. hours_text(item.time_main) .. " + " .. hours_text(item.time_byo)
    if mode == "C" and tonumber(item.time_periods) and tonumber(item.time_periods) > 0 then t = t .. " / " .. item.time_periods end
    return t
end

--[[ One waiting-room entry as the screen needs it:
       { id, handle, name, rank_text, strength, size, size_text, time_text, rated, handicap, komi, comment, joinable } ]]
function DGS.parse_offer(item)
    local user = type(item.user) == "table" and item.user or {}
    local strength, rank_text = DGS.rank_info(user.rating)
    local size = tonumber(item.size)
    return {
        id = item.id, handle = user.handle or "?", name = user.name,
        rank_text = rank_text, strength = strength,
        size = size, size_text = size and (size .. "x" .. size) or "?",
        time_text = DGS.time_text(item),
        rated = item.rated == true or item.rated == "Y" or item.rated == 1 or item.rated == "1",
        handicap = tonumber(item.handicap) or 0, komi = item.komi, comment = item.comment,
        ruleset = item.ruleset, joinable = item.join ~= false and item.join ~= 0 and item.join ~= "0",
        raw = item,
    }
end

--[[ The offers, sorted. order: "rank" (strongest first, then name), "rank_weak", "size", "time", "name" ]]
function DGS.sort_offers(offers, order)
    local function name(o) return tostring(o.handle):lower() end
    local cmp = {
        rank = function(a, b) if a.strength ~= b.strength then return a.strength > b.strength end return name(a) < name(b) end,
        rank_weak = function(a, b) if a.strength ~= b.strength then return a.strength < b.strength end return name(a) < name(b) end,
        size = function(a, b) if (a.size or 0) ~= (b.size or 0) then return (a.size or 0) > (b.size or 0) end return name(a) < name(b) end,
        time = function(a, b) if a.time_text ~= b.time_text then return a.time_text < b.time_text end return name(a) < name(b) end,
        name = function(a, b) return name(a) < name(b) end,
    }
    table.sort(offers, cmp[order or "rank"] or cmp.rank)
    return offers
end

-- "Mac - 6k (+5%) -- 19x19 | J: 30d + 1d"
function DGS.offer_line(o)
    return string.format("%s - %s -- %s | %s", o.handle, o.rank_text, o.size_text, o.time_text)
end

--[[ Open games you may join (suitable = only those you are allowed to join). Returns a list of parsed offers. ]]
function DGS:waiting_room(suitable_only)
    local data, err = self:get_json(
        "/quick_do.php?obj=wroom&cmd=list&with=user_id&filter_suitable=" .. (suitable_only == false and "0" or "1")
        .. "&lstyle=json&limit=100")
    if not data then return nil, err end
    local offers = {}
    for _, item in ipairs(data.list_result or {}) do
        if type(item) == "table" and item.id then offers[#offers + 1] = DGS.parse_offer(item) end
    end
    return offers
end

-- Joining is DGS:join_waiting_room(wrid): true, or nil + DGS's error code (see DGS.JOIN_ERRORS)

DGS.JOIN_ERRORS = {
    not_allowed_for_guest = "Guests cannot join games.",
    waitingroom_game_not_found = "That game is no longer open.",
    max_games = "You already have the most games DGS allows.",
    max_games_opp = "That player already has the most games DGS allows.",
    waitingroom_own_game = "That is your own offer.",
    waitingroom_not_in_rating_range = "Your rating is outside the range this game accepts.",
    waitingroom_not_enough_rated_fin_games = "You have not finished enough rated games for this one.",
    waitingroom_not_in_hero_range = "Your hero level is outside the range this game accepts.",
    waitingroom_not_same_opponent = "You may not play this opponent again yet.",
    no_initial_rating = "You need an initial rating first.",
    internal_error = "DGS had an internal error. Try again later.",
}

--[[ A private message to a player (DGS has no separate in-game chat: a game message goes with a move).
     Returns true, or nil + reason. ]]
function DGS:send_message(handle, subject, text)
    if not self:is_logged_in() then return nil, "not_logged_in" end
    if not handle or handle == "" or not text or text:match("^%s*$") then return nil, "missing_args" end
    local data, err = self:get_json(string.format(
        "/quick_do.php?obj=message&cmd=send_msg&ouser=%s&subj=%s&msg=%s",
        DGS.escape(handle), DGS.escape(subject or "Game"), DGS.escape(text)))
    if not data then return nil, err end
    return true
end

function DGS:join_waiting_room(wrid)
    if not wrid then return nil, "missing_wrid" end
    local data, err = self:get_json("/quick_do.php?obj=wroom&cmd=join&wrid=" .. DGS.escape(wrid))
    if not data then return nil, err end
    return true
end

function DGS:delete_waiting_room(wrid)
    if not wrid then return nil, "missing_wrid" end
    local data, err = self:get_json("/quick_do.php?obj=wroom&cmd=delete&wrid=" .. DGS.escape(wrid))
    if not data then return nil, err end
    return true
end

-- ---------------------------------------------------------------------------
-- Messages: private messages, game invitations and game results (quick_do.php?obj=message, DGS's quick_suite spec).
-- Reading one (info) does not mark it read; asking for a folder with it does.
-- ---------------------------------------------------------------------------

DGS.FOLDER_MAIN, DGS.FOLDER_NEW, DGS.FOLDER_REPLY = 1, 2, 3

local Diagram = require("goreader.core.dgs_diagram")

local function text_of(v) if type(v) == "string" then return v end return "" end
local function id_of(v) if type(v) == "table" then v = v.id end return tonumber(v) end

-- DGS message text is light HTML with its own tags (<game 12>, <user me>): plain lines for the screen
function DGS.plain_text(s)
    s = text_of(s):gsub("\r", "")
    s = s:gsub("<%s*[bB][rR]%s*/?%s*>", "\n"):gsub("<%s*/?%s*[pP]%s*>", "\n")
    s = s:gsub("<%s*game%s+(%d+)%s*,%s*(%d+)%s*>", "game %1, move %2")
    s = s:gsub("<%s*(%a+)%s+(%d+)%s*>", "%1 %2")                  -- <game 123> -> game 123
    s = s:gsub("<%s*user%s+([^>%s]+)%s*>", "%1")
    s = s:gsub("<[^>]*>", "")
    s = s:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&#039;", "'"):gsub("&#39;", "'"):gsub("&nbsp;", " "):gsub("&amp;", "&")
    return (s:gsub("\n\n\n+", "\n\n"):match("^%s*(.-)%s*$"))
end

-- A message as words and board diagrams, in order: { { text = "..." } | { diagram = ... } }
function DGS.message_parts(raw)
    local parts = {}
    for _, part in ipairs(Diagram.split(raw)) do
        if part.diagram then parts[#parts + 1] = part
        else
            local t = DGS.plain_text(part.text)
            if t ~= "" then parts[#parts + 1] = { text = t } end
        end
    end
    return parts
end

local function words_of(parts)
    local out = {}
    for _, p in ipairs(parts) do out[#out + 1] = p.text or "[diagram]" end
    return table.concat(out, "\n")
end

--[[ One message as the screens need it. `need_reply` is DGS's 2 (a reply is wanted); `new` is the NEW folder. ]]
function DGS.parse_message(item)
    local from = type(item.user_from) == "table" and item.user_from or {}
    local folder = id_of(item.folder)
    local need = tonumber(item.need_reply) or 0
    local parts = DGS.message_parts(item.text)
    return {
        id = tonumber(item.id), type = text_of(item.type):upper(), folder = folder,
        from = text_of(from.handle) ~= "" and from.handle or text_of(from.name) ~= "" and from.name or "?",
        subject = DGS.plain_text(item.subject), date = text_of(item.created_at), text = words_of(parts), parts = parts,
        new = folder == DGS.FOLDER_NEW, need_reply = need == 2, can_reply = tonumber(item.can_reply) == 1,
        game_id = tonumber(item.game_id), game_status = text_of(item.game_status),
        settings = type(item.game_settings) == "table" and item.game_settings or nil, raw = item,
    }
end

-- The newest messages that came to you (new, waiting for a reply, and read ones), newest first
function DGS:messages(limit)
    local data, err = self:get_json(
        "/quick_do.php?obj=message&cmd=list&filter_folders=NEW,REPLY,MAIN&with=user_id&lstyle=json&limit=" .. (limit or 30))
    if not data then return nil, err end
    local out = {}
    for _, item in ipairs(data.list_result or {}) do
        if type(item) == "table" and item.id then out[#out + 1] = DGS.parse_message(item) end
    end
    return out
end

-- One message with its text (and, for an open invitation, the game offered). Does not mark it read.
function DGS:message(mid)
    if not mid then return nil, "missing_mid" end
    local data, err = self:get_json("/quick_do.php?obj=message&cmd=info&with=user_id&lstyle=json&mid=" .. DGS.escape(mid))
    if not data then return nil, err end
    local item = (type(data.list_result) == "table" and type(data.list_result[1]) == "table") and data.list_result[1] or data
    if not item.id then return nil, "unknown_message" end
    return DGS.parse_message(item)
end

-- Mark read: DGS does it by moving the message to the Main folder (one waiting for a reply stays under Reply)
function DGS:mark_read(mid)
    if not mid then return nil, "missing_mid" end
    local data, err = self:get_json("/quick_do.php?obj=message&cmd=info&folder=" .. DGS.FOLDER_MAIN .. "&mid=" .. DGS.escape(mid))
    if not data then return nil, err end
    return true
end

local function answer_invitation(self, command, mid, msg)
    if not mid then return nil, "missing_mid" end
    local url = "/quick_do.php?obj=message&cmd=" .. command .. "&mid=" .. DGS.escape(mid)
    if type(msg) == "string" and not msg:match("^%s*$") then url = url .. "&msg=" .. DGS.escape(msg) end
    local data, err = self:get_json(url)
    if not data then return nil, err end
    return true
end
function DGS:accept_invitation(mid, msg) return answer_invitation(self, "accept_inv", mid, msg) end
function DGS:decline_invitation(mid, msg) return answer_invitation(self, "decline_inv", mid, msg) end

-- Delete a message. DGS refuses while one is waiting for a reply.
function DGS:delete_message(mid)
    if not mid then return nil, "missing_mid" end
    local data, err = self:get_json("/quick_do.php?obj=message&cmd=delete_msg&mid=" .. DGS.escape(mid))
    if not data then return nil, err end
    if tonumber(data.failure_count) and tonumber(data.failure_count) > 0 and (tonumber(data.success_count) or 0) == 0 then
        return nil, "not_deleted"
    end
    return true
end

-- A reply to a message (DGS takes the recipient from the message answered)
function DGS:reply_message(mid, subject, text)
    if not mid or type(text) ~= "string" or text:match("^%s*$") then return nil, "missing_args" end
    local data, err = self:get_json("/quick_do.php?obj=message&cmd=send_msg&mid=" .. DGS.escape(mid)
        .. "&subj=" .. DGS.escape(subject or "Re:") .. "&msg=" .. DGS.escape(text))
    if not data then return nil, err end
    return true
end

-- ---------------------------------------------------------------------------
-- KOReader transport (not exercised by the tests; needs the device libraries)
-- ---------------------------------------------------------------------------

function DGS.koreader_transport()
    return function(req)
        local http       = require("socket.http")
        local socket     = require("socket")
        local socketutil = require("socketutil")
        local ltn12      = require("ltn12")
        local sink = {}
        socketutil:set_timeout(socketutil.LARGE_BLOCK_TIMEOUT, socketutil.LARGE_TOTAL_TIMEOUT)
        local code, headers, status = socket.skip(1, http.request{
            url = req.url, method = req.method or "GET", headers = req.headers,
            sink = ltn12.sink.table(sink),
        })
        socketutil:reset_timeout()
        if not code or type(code) ~= "number" then return nil, tostring(code or status or "error") end
        return { code = code, headers = headers, body = table.concat(sink) }
    end
end

return DGS

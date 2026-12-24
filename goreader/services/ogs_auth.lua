--[[
    goreader/services/ogs_auth.lua - signing in to online-go.com with your own
    account, to get the token the realtime socket needs (and to list your games).

        local auth, err = Auth.sign_in{ transport = T, username = "...", password = "..." }
        auth.jwt, auth.user          the socket token and the signed-in user ({id, username, ranking})
        auth:overview()              -> your running games (see Auth.parse_overview)

    The website signs a browser in with a form post and a session cookie, then
    hands that session a personal token in /api/v1/ui/config. Same here:
        1. GET  /api/v1/ui/config      cookies (csrftoken, sessionid)
        2. POST /api/v0/login          {username, password}, JSON, with the csrf token
        3. GET  /api/v1/ui/config      user.anonymous == false, user_jwt = your token

    Nothing is stored here and the password is only ever in the request body
    (never a URL or a log line).

    transport(req) -> { code, headers, body } | nil, err
        req = { url, method, headers, body }
    Errors are short codes: missing_credentials, bad_credentials, unreachable,
    http_<code>, bad_json, not_signed_in.
--]]

local json = require("goreader.services.json")
local Cookies = require("goreader.services.cookies")

local Auth = {}
Auth.__index = Auth

Auth.BASE = "https://online-go.com"

local function cookie_header(jar)
    local parts = {}
    for k, v in pairs(jar) do parts[#parts + 1] = k .. "=" .. v end
    table.sort(parts)
    return table.concat(parts, "; ")
end

function Auth:request(method, path, body)
    local headers = {
        ["User-Agent"] = "GOReader/0.1", ["Accept"] = "application/json",
        ["Cookie"] = cookie_header(self.jar), ["Referer"] = Auth.BASE .. "/",
    }
    if self.jar.csrftoken then headers["X-CSRFToken"] = self.jar.csrftoken end
    local payload
    if body ~= nil then
        payload = json.encode(body)
        headers["Content-Type"] = "application/json"
        headers["Content-Length"] = tostring(#payload)
    end
    local res, err = self.transport{ url = Auth.BASE .. path, method = method, headers = headers, body = payload }
    if not res then return nil, "unreachable", tostring(err) end
    Cookies.merge(self.jar, res.headers and (res.headers["set-cookie"] or res.headers["Set-Cookie"]))
    return res
end

local function parse(res)
    local ok, data = pcall(json.decode, res.body or "")
    if ok and type(data) == "table" then return data end
    return nil
end

--[[ A signed-in page config: returns token, user or nil, code ]]
local function token_from(cfg)
    local user = type(cfg) == "table" and cfg.user
    if type(user) ~= "table" or user.anonymous or type(cfg.user_jwt) ~= "string" or #cfg.user_jwt < 20 then
        return nil, "not_signed_in"
    end
    return cfg.user_jwt, { id = user.id, username = user.username, ranking = user.ranking }
end

function Auth.sign_in(opts)
    local username = opts and opts.username and opts.username:match("^%s*(.-)%s*$") or ""
    local password = opts and opts.password or ""
    if username == "" or password == "" then return nil, "missing_credentials" end
    local self = setmetatable({ transport = assert(opts.transport), jar = {} }, Auth)

    local res, code, detail = self:request("GET", "/api/v1/ui/config")
    if not res then return nil, code, detail end
    if res.code ~= 200 then return nil, "http_" .. tostring(res.code) end

    res, code, detail = self:request("POST", "/api/v0/login", { username = username, password = password })
    if not res then return nil, code, detail end
    local reply = parse(res)
    if res.code == 400 or res.code == 401 or res.code == 403 then
        if reply and reply.error_code == "banned" then return nil, "banned" end
        local msg = reply and reply.error
        if type(msg) == "table" then msg = table.concat(msg, " ") end
        msg = tostring(msg or "")
        if msg == "" or msg:lower():find("password", 1, true) or msg:lower():find("username", 1, true) then
            return nil, "bad_credentials"
        end
        return nil, "refused", msg
    end
    if res.code ~= 200 and res.code ~= 201 and res.code ~= 302 then return nil, "http_" .. tostring(res.code) end
    if reply and reply.redirect then return nil, "sso" end         -- the account signs in through Google, Facebook, ...

    -- the answer is the signed-in page config; if it is not, ask for the config again
    local jwt, user = token_from(reply)
    if not jwt then
        res, code, detail = self:request("GET", "/api/v1/ui/config")
        if not res then return nil, code, detail end
        if res.code ~= 200 then return nil, "http_" .. tostring(res.code) end
        local cfg = parse(res)
        if not cfg then return nil, "bad_json" end
        jwt, user = token_from(cfg)
        if not jwt then return nil, "bad_credentials" end            -- the site did not accept the sign-in
    end
    self.jwt, self.user = jwt, user
    return self
end

--[[ Your running games, newest information first.
     Returns a list of { id, black, white, width, height, my_turn, move_count, speed, name } ]]
function Auth.parse_overview(data, my_id)
    local out = {}
    for _, g in ipairs(type(data) == "table" and data.active_games or {}) do
        if type(g) == "table" and g.id then
            local j = type(g.json) == "table" and g.json or {}
            local clock = type(j.clock) == "table" and j.clock or {}
            -- the record has changed shape over time: players can be objects, or ids with the objects under `players`
            local function player(color)
                local p = g[color]
                if type(p) == "table" then return p end
                local in_players = type(g.players) == "table" and g.players[color]
                if type(in_players) == "table" then return in_players end
                local in_json = type(j.players) == "table" and j.players[color]
                if type(in_json) == "table" then return in_json end
                return { id = type(p) == "number" and p or nil }
            end
            local black, white = player("black"), player("white")
            local mine
            if clock.current_player ~= nil and my_id ~= nil then mine = (clock.current_player == my_id) end
            out[#out + 1] = {
                id = g.id, width = g.width or j.width, height = g.height or j.height,
                black = { id = black.id, username = black.username, rank = black.ranking or black.rank },
                white = { id = white.id, username = white.username, rank = white.ranking or white.rank },
                my_turn = mine == true, move_count = type(j.moves) == "table" and #j.moves or nil,
                speed = (type(j.time_control) == "table" and j.time_control.speed) or g.speed,
                name = g.name or j.game_name,
                data = j,                                   -- the game data itself: the page of games draws each board from it
            }
        end
    end
    -- games waiting for you first
    table.sort(out, function(a, b)
        if a.my_turn ~= b.my_turn then return a.my_turn end
        return (a.id or 0) > (b.id or 0)
    end)
    return out
end

function Auth:overview()
    local res, code, detail = self:request("GET", "/api/v1/ui/overview")
    if not res then return nil, code, detail end
    if res.code == 401 or res.code == 403 then return nil, "not_signed_in" end
    if res.code ~= 200 then return nil, "http_" .. tostring(res.code) end
    local data = parse(res)
    if not data then return nil, "bad_json" end
    return Auth.parse_overview(data, self.user and self.user.id)
end

-- Your finished games, newest first (the website's public list). See Auth.parse_finished
function Auth.parse_finished(data, my_id)
    local out = {}
    for _, g in ipairs(type(data) == "table" and data.results or {}) do
        if type(g) == "table" and g.id then
            local players = type(g.players) == "table" and g.players or {}
            local black = type(players.black) == "table" and players.black or { id = g.black }
            local white = type(players.white) == "table" and players.white or { id = g.white }
            local mine = (my_id ~= nil and black.id == my_id and "B") or (my_id ~= nil and white.id == my_id and "W") or nil
            out[#out + 1] = {
                id = g.id, width = g.width, height = g.height, my_color = mine,
                black = { id = black.id, username = black.username, rank = black.ranking or black.rank },
                white = { id = white.id, username = white.username, rank = white.ranking or white.rank },
                outcome = g.outcome, black_lost = g.black_lost == true, white_lost = g.white_lost == true,
                annulled = g.annulled == true, ended = g.ended,
            }
        end
    end
    return out
end

function Auth:finished_games(limit)
    if not (self.user and self.user.id) then return nil, "not_signed_in" end
    local res, code, detail = self:request("GET", "/api/v1/players/" .. self.user.id
        .. "/games?ended__isnull=false&ordering=-ended&page_size=" .. (limit or 100))
    if not res then return nil, code, detail end
    if res.code == 401 or res.code == 403 then return nil, "not_signed_in" end
    if res.code ~= 200 then return nil, "http_" .. tostring(res.code) end
    local data = parse(res)
    if not data then return nil, "bad_json" end
    return Auth.parse_finished(data, self.user.id)
end

function Auth:game_sgf(game_id)
    local res, code, detail = self:request("GET", "/api/v1/games/" .. tostring(game_id) .. "/sgf")
    if not res then return nil, code, detail end
    if res.code == 401 or res.code == 403 then return nil, "not_signed_in" end
    if res.code ~= 200 then return nil, "http_" .. tostring(res.code) end
    if not (res.body or ""):match("^%s*%(%s*;") then return nil, "not_sgf" end
    return res.body
end

-- The real thing, for KOReader (LuaSocket + LuaSec): supports a request body
function Auth.koreader_transport()
    return function(req)
        local http       = require("socket.http")
        local socket     = require("socket")
        local socketutil = require("socketutil")
        local ltn12      = require("ltn12")
        local sink = {}
        socketutil:set_timeout(15, 30)
        local r = { url = req.url, method = req.method or "GET", headers = req.headers, sink = ltn12.sink.table(sink) }
        if req.body then r.source = ltn12.source.string(req.body) end
        local code, headers, status = socket.skip(1, http.request(r))
        socketutil:reset_timeout()
        if type(code) ~= "number" then return nil, tostring(code or status or "error") end
        return { code = code, headers = headers, body = table.concat(sink) }
    end
end

return Auth

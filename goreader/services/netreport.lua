--[[
    goreader/services/netreport.lua - why can't this reader reach anything? The network part of the Connection test.

    It looks, in turn, at whether Wi-Fi is on and joined, which DNS server the reader has been given, whether names can be looked
    up, whether a connection to a plain address gets out, and whether the DNS servers answer when asked directly. It does not wait
    for KOReader to say it is online (KOReader decides that with a name lookup, so a broken lookup would never let the test run).

        local r = NetReport.run(env)       -> { lines = { ... }, verdict = "...", names_ok = bool }
        NetReport.koreader_env()           the real reader

    When names cannot be looked up it also reloads the DNS settings and tries again: an older C library reads /etc/resolv.conf once
    for each program, so KOReader can go on using what was there before the network was up.

    env: reload() -> true when the settings were read again (optional), wifi_on(), read(path), lookup(name) -> address | nil, reason, connect(address, port) -> true | nil, reason,
         ask(server, name) -> true | nil, reason (a DNS query sent straight to that server), local_address(), now() -> seconds
--]]

local NetReport = {}

NetReport.NAMES = { "online-go.com", "www.dragongoserver.net", "dns.msftncsi.com" }
NetReport.PUBLIC_DNS = "1.1.1.1"                 -- a public DNS server, to compare with the one the network gave

-- The servers named in resolv.conf
function NetReport.nameservers(text)
    local out = {}
    for line in (tostring(text or "") .. "\n"):gmatch("(.-)\n") do
        local ip = line:match("^%s*nameserver%s+(%S+)")
        if ip then out[#out + 1] = ip end
    end
    return out
end

-- The default gateway from /proc/net/route (addresses there are hex, lowest byte first), or nil
function NetReport.gateway(text)
    for line in (tostring(text or "") .. "\n"):gmatch("(.-)\n") do
        local dest, gw = line:match("^%S+%s+(%x+)%s+(%x+)")
        if dest == "00000000" and gw and #gw == 8 and gw ~= "00000000" then
            local parts = {}
            for i = 7, 1, -2 do parts[#parts + 1] = tostring(tonumber(gw:sub(i, i + 1), 16)) end
            return table.concat(parts, ".")
        end
    end
end

-- A DNS question for `name` (an A record), and whether a reply answers it
function NetReport.dns_query(name, id)
    local q = { string.char(math.floor(id / 256), id % 256), "\1\0\0\1\0\0\0\0\0\0" }
    for label in name:gmatch("[^%.]+") do q[#q + 1] = string.char(#label) .. label end
    q[#q + 1] = "\0\0\1\0\1"
    return table.concat(q)
end

function NetReport.dns_answered(reply, id)
    if type(reply) ~= "string" or #reply < 12 then return nil, "no reply" end
    if reply:byte(1) * 256 + reply:byte(2) ~= id then return nil, "a reply to something else" end
    local code = reply:byte(4) % 16
    if code ~= 0 then return nil, "it answered with error " .. code end
    if reply:byte(7) * 256 + reply:byte(8) == 0 then return nil, "it answered with no address" end
    return true
end

local function verdict_for(f)
    if not f.wifi then return "Wi-Fi is off. Turn it on, wait until it has joined, then run the test again." end
    if f.reloaded then return "KOReader was still using old DNS settings. They have been read again and names now work." end
    if f.names_ok then return "Names are looked up correctly." end
    if not f.address then return "Wi-Fi is on but the reader has no address: it has not joined a network." end
    if not f.direct then return "Joined to Wi-Fi, but nothing gets out: a connection to a plain address fails too." end
    if #f.servers == 0 then return "No DNS server is set on the reader, although the internet is reachable." end
    if not f.own_dns and f.public_dns then return "The DNS server the reader was given does not answer; a public one does." end
    if not f.own_dns then return "No DNS server answers, although the internet is reachable." end
    return "The DNS server answers, but lookups inside KOReader fail. Restart KOReader and run the test again."
end

function NetReport.run(env)
    local lines, f = {}, { servers = {} }
    local function add(s) lines[#lines + 1] = s end
    local function timed(fn)
        local t0 = env.now and env.now() or 0
        local ok, a, b = pcall(fn)
        local secs = (env.now and env.now() or 0) - t0
        local took = string.format(" (%.1f s)", secs)
        if not ok then return nil, tostring(a), took end
        return a, b, took
    end

    f.wifi = env.wifi_on() and true or false
    add("Wi-Fi: " .. (f.wifi and "on" or "off"))
    f.address = env.local_address()
    add("This reader's address: " .. tostring(f.address or "none"))
    add("Gateway: " .. tostring(NetReport.gateway(env.read("/proc/net/route")) or "none"))
    local resolv = env.read("/etc/resolv.conf")
    f.servers = NetReport.nameservers(resolv)
    add("DNS servers (/etc/resolv.conf): " .. (#f.servers > 0 and table.concat(f.servers, ", ") or (resolv and "none listed" or "file missing")))

    add("")
    local function look_up(title)
        add(title)
        local good = 0
        for _, name in ipairs(NetReport.NAMES) do
            local ip, why, took = timed(function() return env.lookup(name) end)
            if ip then good = good + 1 end
            add("  " .. name .. ": " .. (ip and ip or ("failed, " .. tostring(why))) .. took)
        end
        return good == #NetReport.NAMES
    end
    f.names_ok = look_up("Looking up names:")
    if not f.names_ok and env.reload then
        add("")
        if timed(env.reload) then
            f.names_ok = look_up("Looking up again, after reading the DNS settings again:")
            f.reloaded = f.names_ok
        else
            add("The DNS settings could not be read again on this reader.")
        end
    end

    add("")
    local ok, why, took = timed(function() return env.connect(NetReport.PUBLIC_DNS, 443) end)
    f.direct = ok and true or false
    add("Connecting straight to " .. NetReport.PUBLIC_DNS .. ": " .. (ok and "works" or ("failed, " .. tostring(why))) .. took)

    local asked = {}
    local function ask(server)
        local a, err, t = timed(function() return env.ask(server, NetReport.NAMES[1]) end)
        add("Asking DNS server " .. server .. " directly: " .. (a and "it answers" or ("failed, " .. tostring(err))) .. t)
        asked[server] = true
        return a and true or false
    end
    for _, server in ipairs(f.servers) do if ask(server) then f.own_dns = true end end
    if not asked[NetReport.PUBLIC_DNS] then f.public_dns = ask(NetReport.PUBLIC_DNS) else f.public_dns = f.own_dns end

    return { lines = lines, verdict = verdict_for(f), names_ok = f.names_ok }
end

-- The reader itself (LuaSocket)
function NetReport.koreader_env()
    local socket = require("socket")
    local env = {}
    function env.wifi_on() return require("goreader.app.env").wifi_on() end
    function env.read(path)
        local fh = io.open(path, "r")
        if not fh then return nil end
        local text = fh:read("*a"); fh:close()
        return text
    end
    function env.now() return socket.gettime() end
    function env.reload()                           -- the C library's res_init (glibc names it __res_init)
        local has_ffi, ffi = pcall(require, "ffi")
        if not has_ffi then return false end
        pcall(ffi.cdef, "int res_init(void); int __res_init(void);")
        for _, fn in ipairs({ "res_init", "__res_init" }) do
            local ok, result = pcall(function() return ffi.C[fn]() end)
            if ok then return result == 0 end
        end
        return false
    end
    function env.lookup(name)
        local ip, why = socket.dns.toip(name)
        if ip then return ip end
        return nil, why
    end
    function env.connect(address, port)
        local s = socket.tcp()
        s:settimeout(6)
        local ok, why = s:connect(address, port)
        s:close()
        if ok then return true end
        return nil, why
    end
    function env.ask(server, name)
        local s = socket.udp()
        s:settimeout(5)
        local id = math.random(1, 65535)
        local sent, why = s:sendto(NetReport.dns_query(name, id), server, 53)
        if not sent then s:close(); return nil, why end
        local reply, rwhy = s:receive()
        s:close()
        if not reply then return nil, rwhy end
        return NetReport.dns_answered(reply, id)
    end
    function env.local_address()                    -- the address a packet would leave from (nothing is sent)
        local s = socket.udp()
        local ok = s:setpeername(NetReport.PUBLIC_DNS, 53)
        local ip = ok and s:getsockname() or nil
        s:close()
        if ip and ip ~= "0.0.0.0" then return ip end
    end
    return env
end

return NetReport

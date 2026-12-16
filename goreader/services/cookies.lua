--[[
    goreader/services/cookies.lua - the cookie jar of the Dragon Go Server and OGS sign-ins: keep what a Set-Cookie header sets.

        Cookies.merge(jar, header)      header: the Set-Cookie value, or a list of them (LuaSocket joins several with ", ")
--]]
local Cookies = {}

-- Attribute names that can appear in Set-Cookie but are not cookies, and whose values (expires=Wed, 09-Jun...) contain commas
local ATTRS = {
    expires = true, path = true, domain = true, ["max-age"] = true,
    secure = true, httponly = true, samesite = true, version = true,
}

function Cookies.merge(jar, header)
    if not header then return end
    if type(header) == "table" then header = table.concat(header, ", ") end
    for name, value in header:gmatch("([%w_%-]+)%s*=%s*([^;,]+)") do
        if not ATTRS[name:lower()] then jar[name] = value end
    end
end

return Cookies

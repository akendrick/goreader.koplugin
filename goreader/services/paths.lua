--[[
    goreader/services/paths.lua - where GOReader's files and the library are.

    On a Kobo that is /mnt/onboard (where KOReader keeps the books). On anything else (an Android reader, say) there is no
    such folder, so KOReader's own home folder is used: the same layout, under that folder. A Kobo is never affected: as long
    as /mnt/onboard exists, it is the base.
--]]
local Paths = {}

Paths.KOBO = "/mnt/onboard"

local function is_dir(lfs, p) return type(p) == "string" and p ~= "" and lfs.attributes(p, "mode") == "directory" end

function Paths.base()
    if Paths._base then return Paths._base end
    local base = Paths.KOBO
    local ok_lfs, lfs = pcall(require, "libs/libkoreader-lfs")
    if ok_lfs and type(lfs) == "table" and lfs.attributes and not is_dir(lfs, Paths.KOBO) then
        local home
        if type(G_reader_settings) == "table" and G_reader_settings.readSetting then
            local ok, h = pcall(function() return G_reader_settings:readSetting("home_dir") end)
            if ok then home = h end
        end
        if not is_dir(lfs, home) then
            local ok, h = pcall(function() return require("device").home_dir end)
            home = ok and h or nil
        end
        if is_dir(lfs, home) then base = (home:gsub("/+$", "")) end
    end
    Paths._base = base
    return base
end

-- A path under the base, "/.goreader/games" for example
function Paths.under(rest) return Paths.base() .. rest end

return Paths

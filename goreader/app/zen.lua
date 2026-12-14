--[[
    goreader/app/zen.lua - GOReader in ZenOS (zenos.koplugin), when that is installed.

    Registers a Home widget with ZenOS's own hook (__ZENOS_REGISTER_HOME_ITEM: see its README, "Plugin integration"); the
    reader turns it on under Zen Settings > Home > Widgets. And puts GOReader's two icons in KOReader's icons folder, where
    ZenOS's icon chooser finds them for its navbar and launcher. Without ZenOS nothing here does anything.
--]]
local Zen = {}

Zen.ID = "goreader.home"
Zen.ICONS = { "goreader.svg", "go_books.svg" }

function Zen.register_hook()
    return rawget(_G, "__ZENOS_REGISTER_HOME_ITEM") or rawget(_G, "__ZEN_UI_REGISTER_HOME_ITEM")
end

-- The running GOReader (KOReader makes a new one for the file manager and for each book), or the one that registered
local function current(plugin)
    local ok, loader = pcall(require, "pluginloader")
    local live = ok and type(loader) == "table" and loader.loaded_plugins and loader.loaded_plugins.goreader
    return (type(live) == "table" and live.zen_items and live) or plugin
end

-- Copy the icons into KOReader's icons folder, once each; a file already there (the reader's own) is left alone
function Zen.install_icons(from_dir, to_dir, lfs)
    local copied = 0
    lfs.mkdir(to_dir)
    for _, name in ipairs(Zen.ICONS) do
        local to = to_dir .. "/" .. name
        if not lfs.attributes(to, "mode") then
            local src = io.open(from_dir .. "/" .. name, "rb")
            if src then
                local data = src:read("*a"); src:close()
                local dst = io.open(to, "wb")
                if dst then dst:write(data); dst:close(); copied = copied + 1 end
            end
        end
    end
    return copied
end

function Zen.register(plugin)
    local register = Zen.register_hook()
    if not register then return false end
    local ok = pcall(register, Zen.ID, function(ctx)
        local g = current(plugin)
        return require("goreader.ui.zenwidget"):new{
            width = ctx.width, height = ctx.height, items = g:zen_items(),
            on_title = function() current(plugin):showHome() end,
        }
    end, { label = "GOReader", size = "s" })
    pcall(function()
        if plugin.path then
            Zen.install_icons(plugin.path .. "/icons", require("datastorage"):getDataDir() .. "/icons", require("libs/libkoreader-lfs"))
        end
    end)
    return ok
end

return Zen

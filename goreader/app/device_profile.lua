--[[
    goreader/app/device_profile.lua - which reader is this, and what can it do?

    One GOReader runs on every supported Kobo. This module answers, from what KOReader reports, which one it is and
    which set of screens to use:
        layout "forma"  today's screens (the Kobo Forma, frozen: bug fixes only). Also the safe choice for any
                        device not listed here.
        layout "large"  the Elipsa 2E's own screens.

        local P = DeviceProfile.current()          -- cached; reads KOReader's Device
        P.id, P.name, P.layout, P.width, P.height, P.dpi, P.px_per_mm, P.has_keys, P.has_pen, P.is_mtk

    The product ids are the ones in the Kobo's .kobo/version file (they are FBInk's device codes); `tools/kobo_identify.lua`
    uses the same table, so the deploy script and the plugin agree.
]]

local DeviceProfile = {}

-- The devices GOReader is built for
DeviceProfile.PROFILES = {
    forma = {
        id = "forma", name = "Kobo Forma", layout = "forma",
        koreader_model = "Kobo_frost", product_ids = { 377, 380 },
        width = 1440, height = 1920, dpi = 300,
        -- only when the new (large) design is chosen for it in Settings (device.layout): the density its millimetres are drawn at, so that
        -- the Elipsa's screens fit this smaller, sharper page
        large_ui_dpi = 190,
        has_keys = true, has_pen = false, is_mtk = false, always_portrait = false,
    },
    elipsa2e = {
        id = "elipsa2e", name = "Kobo Elipsa 2E", layout = "large",
        koreader_model = "Kobo_condor", product_ids = { 389 },
        width = 1404, height = 1872, dpi = 227,
        -- the density a "millimetre" of GOReader's screens is drawn at. At the panel's 227 the icons and text took up too much of
        -- the page, at KOReader's usual 120 they were too small: this is the size chosen on the device, between the two.
        ui_dpi = 170,
        has_keys = false, has_pen = true, is_mtk = true, always_portrait = true,
    },
}

-- Other Kobos we can name but have not built for (they get the safe "forma" layout)
DeviceProfile.OTHER_NAMES = {
    [383] = "Kobo Sage", [387] = "Kobo Elipsa",
}

local by_model, by_product = {}, {}
for _, p in pairs(DeviceProfile.PROFILES) do
    by_model[p.koreader_model] = p
    for _, n in ipairs(p.product_ids) do by_product[n] = p end
end

local function copy(t) local o = {}; for k, v in pairs(t) do o[k] = v end; return o end

local LAYOUTS = { forma = true, large = true }

--[[ info: what is known about the device (all optional): model (KOReader's name, e.g. "Kobo_condor"), width, height, dpi,
     has_keys, is_mtk. override: "forma", "large", or anything else for "decide from the device". ]]
function DeviceProfile.detect(info, override)
    info = info or {}
    local base = info.model and by_model[info.model]
    local p
    if base then
        p = copy(base); p.known = true
    else
        p = { id = "unknown", layout = "forma", known = false, has_pen = false, has_keys = false, is_mtk = false,
              always_portrait = false,
              name = info.model and ("Unlisted device (" .. tostring(info.model) .. ")") or "Unknown device" }
    end
    p.product_ids = nil
    p.koreader_model = info.model or p.koreader_model
    -- what the device itself reports wins over the table
    if type(info.width) == "number" then p.width = info.width end
    if type(info.height) == "number" then p.height = info.height end
    -- The density KOReader reports is the reader's DPI *setting* (the Elipsa 2E on 120 here, its panel being 227), not the panel's. For a
    -- device in the table the panel's own density is what "a millimetre" is, so that "a button 13 mm tall" is 13 mm; only a device
    -- that is not listed is taken at what it reports.
    p.reported_dpi = (type(info.dpi) == "number" and info.dpi > 0) and info.dpi or nil
    if p.reported_dpi and not p.known then p.dpi = p.reported_dpi end
    if info.has_keys ~= nil then p.has_keys = info.has_keys and true or false end
    if info.is_mtk ~= nil then p.is_mtk = info.is_mtk and true or false end
    p.layout_forced = false
    if LAYOUTS[override] and override ~= p.layout then p.layout = override; p.layout_forced = true end
    local draw_dpi = (p.layout == "large" and p.large_ui_dpi) or p.ui_dpi or p.dpi
    p.px_per_mm = draw_dpi and (draw_dpi / 25.4) or nil
    return p
end

-- A device by the product id in .kobo/version (a number such as 389); nil, name when it is another Kobo
function DeviceProfile.by_product_id(n)
    n = tonumber(n)
    if n and by_product[n] then return by_product[n] end
    return nil, n and DeviceProfile.OTHER_NAMES[n] or nil
end

--[[ The text of a .kobo/version file: "serial,x,firmware,x,x,00000000-0000-0000-0000-000000000389".
     Returns { firmware = "4.38.23852", product_id = 389 } or nil, why. The serial is deliberately not returned. ]]
function DeviceProfile.parse_version(text)
    if type(text) ~= "string" or text == "" then return nil, "empty" end
    local parts = {}
    for field in (text:gsub("[\r\n]", "") .. ","):gmatch("([^,]*),") do parts[#parts + 1] = field end
    if #parts < 6 then return nil, "unexpected format" end
    local id = tonumber(parts[#parts]:match("(%d+)%s*$"))
    if not id then return nil, "no product id" end
    return { firmware = parts[3], product_id = id }
end

local function safe(fn, ...)
    local ok, v = pcall(fn, ...)
    if ok then return v end
    return nil
end

-- What KOReader says about this device (every part optional, never an error)
function DeviceProfile.read_device()
    local ok, Device = pcall(require, "device")
    if not ok or type(Device) ~= "table" then return {} end
    local info = { model = type(Device.model) == "string" and Device.model or nil }
    local scr = Device.screen
    if type(scr) == "table" then
        if scr.getWidth then info.width = safe(scr.getWidth, scr) end
        if scr.getHeight then info.height = safe(scr.getHeight, scr) end
        if scr.getDPI then info.dpi = safe(scr.getDPI, scr) end
    end
    if type(Device.hasKeys) == "function" then info.has_keys = safe(Device.hasKeys, Device) end
    if type(Device.isMTK) == "function" then info.is_mtk = safe(Device.isMTK, Device) end
    return info
end

local cached
local stored_override = "auto"

-- Remember the Settings choice ("auto", "forma", "large") for every later current() without an argument
function DeviceProfile.use_override(choice)
    stored_override = LAYOUTS[choice] and choice or "auto"
end

-- The profile of this device, read once. `override` ("auto", "forma", "large") is the Settings choice; without one the
-- remembered choice (use_override) applies.
function DeviceProfile.current(override)
    if override == nil then override = stored_override end
    if not LAYOUTS[override] then override = "auto" end                  -- nonsense means "decide from the device"
    if not cached or cached.override ~= override then
        cached = { profile = DeviceProfile.detect(DeviceProfile.read_device(), override), override = override }
    end
    return cached.profile
end

function DeviceProfile.reset() cached = nil end

-- Is this the Elipsa's large layout? (the Forma's screens are frozen and are everywhere the "else")
function DeviceProfile.large() return DeviceProfile.current().layout == "large" end

function DeviceProfile.describe(p)
    return string.format("%s (%s): %s layout%s, %sx%s @ %s dpi, %s, %s%s", p.name, p.id, p.layout,
        p.layout_forced and " (chosen in Settings)" or "", tostring(p.width), tostring(p.height), tostring(p.dpi),
        p.has_keys and "page-turn keys" or "no page-turn keys", p.has_pen and "pen" or "no pen",
        p.is_mtk and ", MediaTek screen" or "")
end

return DeviceProfile

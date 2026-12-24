--[[
    goreader/app/dgs_messages.lua - your Dragon Go Server messages: private messages, game invitations (accept or decline) and
    results (a resignation arrives as one). Reached from DGS (a "Mail" button on the large screen, and a question when there is
    something new). Nothing is sent without a tap on a button that says what it does.

        Messages.summary(list)           -> nil, or "2 new: 1 invitation, 1 game result"
        Messages.show(app, client, list, opts)    -- the list; opts.changed() after an invitation is accepted (the games are reloaded)
--]]
local UIManager = require("ui/uimanager")
local Env       = require("goreader.app.env")
local DGS       = require("goreader.services.dgs")

local Messages = {}

local KIND = { INVITATION = "Invitation", DISPUTED = "Invitation (disputed)", RESULT = "Game result", NORMAL = "Message" }
function Messages.kind(m) return KIND[m.type] or "Message" end

-- What is waiting: unread ones and invitations still open. nil when there is nothing.
function Messages.pending(list)
    local out = {}
    for _, m in ipairs(list or {}) do
        if m.new or m.need_reply then out[#out + 1] = m end
    end
    return out
end

function Messages.summary(list)
    local waiting = Messages.pending(list)
    if #waiting == 0 then return nil end
    local n = { invitation = 0, result = 0, message = 0 }
    for _, m in ipairs(waiting) do
        if m.type == "INVITATION" or m.type == "DISPUTED" then n.invitation = n.invitation + 1
        elseif m.type == "RESULT" then n.result = n.result + 1
        else n.message = n.message + 1 end
    end
    local parts = {}
    local function add(count, one, many) if count > 0 then parts[#parts + 1] = count .. " " .. (count == 1 and one or many) end end
    add(n.invitation, "invitation", "invitations"); add(n.result, "game result", "game results"); add(n.message, "message", "messages")
    return #waiting .. " new: " .. table.concat(parts, ", ")
end

-- The settings of a game offered, one line each (only what DGS sent)
function Messages.invitation_text(settings)
    if not settings then return "" end
    local lines = {}
    local function add(label, value) if value ~= nil and value ~= "" and tostring(value) ~= "0" then lines[#lines + 1] = label .. ": " .. tostring(value) end end
    local size = tonumber(settings.size)
    if size then lines[#lines + 1] = "Board: " .. size .. "x" .. size end
    add("Handicap type", settings.handicap_type)
    add("Handicap", settings.calc_handicap or settings.handicap)
    local komi = settings.calc_komi or settings.komi
    if komi ~= nil and komi ~= "" then lines[#lines + 1] = "Komi: " .. tostring(komi) end
    add("Your colour", settings.calc_color)
    add("Rules", settings.ruleset)
    if settings.time_mode or settings.time_limit then lines[#lines + 1] = "Time: " .. DGS.time_text(settings) end
    local rated = settings.rated
    if rated ~= nil then lines[#lines + 1] = (rated == true or rated == 1 or rated == "1" or rated == "Y") and "Rated" or "Free (not rated)" end
    return table.concat(lines, "\n")
end

local function retry(app, client, fn)
    local a, b = fn()
    if a == nil and b == "not_logged_in" then
        local user = Env.settings():get("dgs.user")
        if client:login(user, client.password or "") then return fn() end
    end
    return a, b
end

local function mine_to_keep(app, ids)
    if app.store then pcall(function() app:store():mark_mail_read(ids) end) end
end

-- Mark messages as read: DGS is told (one waiting for a reply stays where it is there), and this reader remembers
function Messages.mark_read(app, client, list, done)
    Env.with_progress("Marking as read…", function()
        local failed = 0
        for _, m in ipairs(list) do
            local ok = retry(app, client, function() return client:mark_read(m.id) end)
            if ok then m.new, m.need_reply = false, false else failed = failed + 1 end
        end
        local ids = {}
        for _, m in ipairs(list) do if not m.new then ids[#ids + 1] = m.id; m.dismissed, m.need_reply = true, false end end
        mine_to_keep(app, ids)
        if failed > 0 then Env.info("DGS could not mark " .. failed .. (failed == 1 and " message." or " messages.")) end
        done()
    end)
end

-- One message: its text, what can be done with it, and back to the list
function Messages.open(app, client, message, opts)
    Env.with_progress("Loading the message…", function()
        local full, err = retry(app, client, function() return client:message(message.id) end)
        if not full then Env.info("Could not load the message (" .. tostring(err) .. ")."); return opts.back() end
        if full.from == "?" then full.from = message.from end
        if full.subject == "" then full.subject = message.subject end
        if message.new then retry(app, client, function() return client:mark_read(full.id) end); message.new = false end
        Messages.detail(app, client, full, message, opts)
    end)
end

-- The banner shown above the games when something is waiting
function Messages.banner_text(list)
    local summary = Messages.summary(list)
    if not summary then return nil end
    return "Messages  \194\183  " .. summary .. "  \194\183  tap to read"
end

function Messages.detail(app, client, m, listed, opts)
    local invited = (m.type == "INVITATION" or m.type == "DISPUTED") and m.game_status:upper() == "INVITED"
    local parts = {}
    local offer = invited and Messages.invitation_text(m.settings) or ""
    if offer ~= "" then parts[#parts + 1] = { text = offer } end
    for _, p in ipairs(m.parts or (m.text ~= "" and { { text = m.text } } or {})) do parts[#parts + 1] = p end
    if m.type == "INVITATION" and not invited then parts[#parts + 1] = { text = "(This invitation has been answered.)" } end
    local actions = {}
    if invited then
        actions[#actions + 1] = { "accept", "Accept the game" }
        actions[#actions + 1] = { "decline", "Decline" }
    end
    local from_player = m.from ~= nil and m.from ~= "?" and m.from ~= ""
    if (m.can_reply or (from_player and m.type ~= "RESULT")) and not invited then actions[#actions + 1] = { "reply", "Reply" } end
    if listed.new or listed.need_reply then actions[#actions + 1] = { "seen", "Mark as read" } end
    if not invited then actions[#actions + 1] = { "delete", "Delete" } end
    local function again() Messages.detail(app, client, m, listed, opts) end
    local function act(id)
        if id == "seen" then
            Messages.mark_read(app, client, { listed }, opts.back)
        elseif id == "delete" then
            Env.choice_dialog("Delete this message from " .. m.from .. "?\nIt cannot be undone.",
                { { "yes", "Delete" }, { "no", "Cancel" } }, function(sure)
                if sure ~= "yes" then return again() end
                Env.with_progress("Deleting…", function()
                    local ok, err = retry(app, client, function() return client:delete_message(m.id) end)
                    if not ok then
                        Env.info((listed.need_reply or err == "not_deleted") and "DGS does not let a message be deleted while it waits for a reply."
                            or ("Could not delete (" .. tostring(err) .. ")."))
                        return again()
                    end
                    listed.deleted, listed.new, listed.need_reply = true, false, false
                    Env.info("Deleted.", 2)
                    opts.back()
                end)
            end, again)
        elseif id == "accept" or id == "decline" then
            -- a second tap on a button that names what happens: accepting starts a game
            Env.choice_dialog(id == "accept" and ("Accept the game offered by " .. m.from .. "? It starts at once.")
                or ("Decline the game offered by " .. m.from .. "?"),
                { { "yes", id == "accept" and "Yes, accept" or "Yes, decline" }, { "no", "Cancel" } }, function(sure)
                if sure ~= "yes" then return again() end
                Env.with_progress(id == "accept" and "Accepting…" or "Declining…", function()
                    local ok, err = retry(app, client, function()
                        if id == "accept" then return client:accept_invitation(m.id) end
                        return client:decline_invitation(m.id)
                    end)
                    if not ok then Env.info("DGS did not take that (" .. tostring(err) .. ")."); return opts.back() end
                    listed.new, listed.need_reply = false, false
                    Env.info(id == "accept" and ("You accepted the game with " .. m.from .. ".") or "Invitation declined.", 3)
                    if id == "accept" and opts.changed then return opts.changed() end
                    opts.back()
                end)
            end, again)
        elseif id == "reply" then
            Env.write_message("Reply to " .. m.from, m.text, "Send", function(text)
                if not text or text:match("^%s*$") then return again() end
                Env.with_progress("Sending…", function()
                    local subject = m.subject:match("^[Rr][Ee]:") and m.subject or ("Re: " .. m.subject)
                    local ok, err = retry(app, client, function()
                        if m.can_reply then return client:reply_message(m.id, subject, text) end
                        return client:send_message(m.from, subject, text)       -- DGS will not take it as an answer: a new message
                    end)
                    if ok then listed.new, listed.need_reply = false, false end
                    Env.info(ok and "Sent." or ("Could not send (" .. tostring(err) .. ")."), ok and 2 or nil)
                    opts.back()
                end)
            end)
        end
    end
    local MessageView = require("goreader.ui.messageview")
    local view = MessageView:new{
        home_action = app.home_action and app:home_action() or nil, section = app.section and app:section(false) or nil,
        heading = Messages.kind(m) .. " from " .. m.from, subject = m.subject, date = (m.date or ""):sub(1, 16),
        parts = parts, actions = actions, on_action = act, on_close = function() opts.back() end,
    }
    UIManager:show(view)
    return view
end

-- The list, newest first. New and unanswered ones are in bold with a dot.
function Messages.show(app, client, list, opts)
    opts = opts or {}
    local large = require("goreader.app.device_profile").large()
    local Menu = large and require("goreader.ui.listscreen") or require("ui/widget/menu")
    local items = {}
    for i = #list, 1, -1 do if list[i].deleted then table.remove(list, i) end end
    local waiting_now = Messages.pending(list)
    if #waiting_now > 0 then
        items[1] = { text = "\226\156\147  Mark all as read (" .. #waiting_now .. ")", mandatory = "", bold = false, mark_all = waiting_now, action = { true } }
    end
    for _, m in ipairs(list) do
        local waiting = m.new or m.need_reply
        items[#items + 1] = {
            text = (waiting and "\226\151\143 " or "   ") .. Messages.kind(m) .. "  \194\183  " .. m.from .. "  \194\183  " .. m.subject,
            mandatory = (m.date or ""):sub(1, 10), message = m, action = { m },
        }
    end
    if #items == 0 then items[1] = { text = "No messages.", mandatory = "" } end
    local screen
    local function close() if screen then UIManager:close(screen); screen = nil end end
    local function again() Messages.show(app, client, list, opts) end
    screen = Menu:new{
        title = "DGS messages", item_table = items,
        home_action = app.home_action and app:home_action() or nil, section = app.section and app:section(false) or nil,
        covers_fullscreen = true, is_borderless = true, is_popout = false, title_multilines = true,
        onMenuSelect = function(_, item)
            if item.mark_all then close(); return Messages.mark_read(app, client, item.mark_all, again) end
            if not item.message then return end
            close()
            Messages.open(app, client, item.message, { back = again, changed = opts.changed })
        end,
        close_callback = function() close(); if opts.closed then opts.closed() end end,
    }
    UIManager:show(screen)
    return screen
end

return Messages

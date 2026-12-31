-- Notification interaction state shared by history and popups.
local M = {}

local notifications = require("lib.notifications")
local util = require("lib.util")
local store = require("lib.store")
local idle = require("lib.idle")
local disclosure = require("lib.disclosure")
local ui_state = require("lib.ui_state")
local weather = require("lib.weather")
local theme = require("config.theme")
local icons = require("config.icons")
local actions = require("lib.actions")

-- The Supervisor is silent until a tier is set.
local SOUNDS = "/usr/share/sounds/freedesktop/stereo/"
mantle.notifications:set_sound("low", SOUNDS .. "message.oga")
mantle.notifications:set_sound("normal", SOUNDS .. "message.oga")
mantle.notifications:set_sound("critical", SOUNDS .. "bell.oga")
-- Discord plays its own message sound; ours on top doubles it.
mantle.notifications:set_app_muted("vesktop", true)

-- The engine forgets Do Not Disturb with the shell.
mantle.storage:on_change(function(_, previous)
    if previous == nil and store.notifications_dnd:get() then mantle.notifications:set_dnd(true) end
end)
mantle.notifications:on_change(function(now, before)
    if before and now.dnd ~= before.dnd then store:set("notifications_dnd", now.dnd) end
end)

-- Do Not Disturb is one choice over two settings: DND itself and the rule that mutes popups while the screen is shared.
M.DND = { off = "Off", sharing = "While sharing", on = "On" }
M.dnd = computed({ mantle.notifications, store.notifications_dnd_while_sharing }, function(payload, sharing)
    return payload.dnd and "on" or sharing and "sharing" or "off"
end, "sharing")
---@param mode "off"|"sharing"|"on"
function M.set_dnd(mode)
    mantle.notifications:set_dnd(mode == "on")
    -- "On" keeps the sharing rule for when it is turned off again.
    if mode ~= "on" then store:set("notifications_dnd_while_sharing", mode == "sharing") end
end

local NEXT_DND = { off = "sharing", sharing = "on", on = "off" }
actions.add {
    id = "dnd",
    name = "Do Not Disturb",
    icon = icons.bell_off,
    group = "Switches",
    at = 4,
    words = "dnd, quiet, silence",
    on = util.is(M.dnd, "on"),
    state = M.dnd:map(function(mode) return M.DND[mode] end),
    verb = function() return "Change to " .. M.DND[NEXT_DND[M.dnd:get()]] end,
    run = function()
        local mode = NEXT_DND[M.dnd:get()]
        M.set_dnd(mode)
        return "Do Not Disturb: " .. M.DND[mode]
    end,
}

-- What the history held when the shell last stopped, or `false` until it is read.
---@type StateSignal<table[]|false>
local restored = state("notification_restored", false)
local function drop_restored(gone)
    local old = restored:get()
    if old and #old > 0 then restored:set(util.filter(old, function(notification) return not gone(notification) end)) end
end

-- Key by id + timestamp so replaced content pops again. Dismiss also removes history.
M.popup_seen = state("notification_popup_seen", {})

-- An urgent `transient` one is on no list, so it stays a popup until its minute is over.
---@param waiting? table[] Arrivals the history held back, which still pop up once it closes.
function M.mark_popups_seen(waiting)
    local before, seen = M.popup_seen:get(), {}
    for _, notification in ipairs((mantle.notifications:get() or {}).feed or {}) do
        local key = notifications.notification_key(notification)
        seen[key] = before[key] or notification.urgency ~= "critical" or not notification.transient
    end
    for _, notification in ipairs(waiting or {}) do
        seen[notifications.notification_key(notification)] = nil
    end
    M.popup_seen:set(seen)
    M.replying:set({})
end

local function screencast(privacy, wanted)
    return wanted and #privacy.screencast_users > 0
end

M.sharing = computed({ mantle.privacy, store.notifications_dnd_while_sharing }, screencast, false)

computed({ M.sharing, idle.blanked, mantle.lock }, function(sharing, blanked, lock)
    return sharing or blanked or lock.active
end, false):on_change(function(quiet)
    mantle.notifications:set_quiet(quiet)
end)

-- Retire the popup while retaining its history entry.
function M.hide_popup(notification)
    M.popup_seen:set(util.with(M.popup_seen:get(), notifications.notification_key(notification), true))
end

-- What the clock panel shows with nothing to read: the bar's tooltip has the month, so the hours ahead.
local function idle_view()
    local status = weather.status:get()
    return (status == "ok" or status == "old") and "weather" or "system"
end

-- Opening is the moment to prune: a day-old normal entry is noise by then.
function M.open_history()
    local now = os.time()
    for _, notification in ipairs((mantle.notifications:get() or {}).feed or {}) do
        if notifications.stale(notification, now) then
            mantle.notifications:dismiss(notification.id)
        end
    end
    drop_restored(function(notification) return notifications.stale(notification, now) end)
    M.mark_popups_seen()
    if M.view:get() == "" then
        local listed = util.find(M.history:get(),
            function(notification) return not notifications.stale(notification, now) end)
        M.view:set(listed and "messages" or idle_view())
    end
end

-- What the clock panel shows: "messages", "month", "weather" or "system". "" until it opens, then set once, so
-- neither a first message nor the last one gone turns the page under the reader.
M.view = disclosure.state("clock_view", "")
-- Days from today and months from this one.
M.weather_day = disclosure.state("clock_weather_day", 0)
M.month = disclosure.state("clock_month", 0)

-- Tables keep dynamic notification IDs from growing the signal registry.
-- By group key: `true` open, "closing" while its members fold away, else absent.
M.expanded_groups = disclosure.state("notification_expanded_groups", {})
M.expanded_messages = disclosure.state("notification_expanded_messages", {})
-- Popups with an open reply field, by id; the panel's opens with its row.
M.replying = disclosure.state("notification_replying", {})
-- A fold's length and the frame that settles it.
local FOLD_MS = theme.motion.resize.duration + 32
-- Those that were open a fold ago, so an open one among them has its whole height.
local function unfolded(open)
    return delay(open, FOLD_MS):map(function(was) return type(was) == "table" and was or {} end)
end
M.unfolded_messages, M.unfolded_groups = unfolded(M.expanded_messages), unfolded(M.expanded_groups)
-- With those still folding. Not in the row, which can be rebuilt halfway: a new `delay` forgets.
M.shown_messages = computed({ M.expanded_messages, delay(M.expanded_messages, theme.motion.resize.duration) },
    function(now, was)
        local shown = {}
        for _, keys in ipairs({ now, was }) do
            for key, on in pairs(type(keys) == "table" and keys or {}) do shown[key] = shown[key] or on end
        end
        return shown
    end)
-- Which way the cards of a list go to close up after one has gone or to make room for one, and "" at rest. By card:
-- a message that comes or goes inside one eases that card, and those below follow it frame by frame.
---@param groups Signal<table[]>
---@return Signal<"up"|"down"|"">
function M.moving(name, groups, ms)
    local way = state(name, "up")
    local listed = groups:map(function(list) return util.map(list, function(group) return group.key end) end)
    listed:on_change(function(now, before) way:set(#now < #(before or {}) and "up" or "down") end)
    return computed({ pulse(listed:map(table.concat), ms), way }, function(on, to) return on and to or "" end, "")
end

local group_timers = {}

-- One native field buffer; the ID keeps Send on A from sending B's draft.
local draft = state("notification_reply", { id = 0, text = "" })
M.reply_active_id = draft:map(function(held) return held.text ~= "" and held.id or 0 end)
M.reply_ready_id = draft:map(function(held) return held.text:find("%S") and held.id or 0 end)

-- What a new reply field starts with: a closed panel or a folded group drops its fields, not the draft.
function M.reply_text(id)
    return draft:map(function(held) return held.id == id and held.text or "" end)
end

-- What was dismissed in the panel goes for good after this long, or when the panel closes: the engine has
-- no way back. By `notification_key`, held until it has left the feed.
local UNDO_MS = 5000
local leaving = state("notification_leaving", {})
M.can_undo = state("notification_can_undo", false)
local leave_timer
-- Answered here since the panel opened, by id, with their `answer`: the sender's copy ends with the reply.
M.answered = disclosure.state("notification_answered", {})

-- And from a popup, which shows it for a moment.
local SENT_MS = 1200
local sent = state("notification_sent", {})
-- A reload took the timers along.
if next(sent:get()) then sent:set({}) end

-- `list` with those of `replies` in their messages' places.
local function with_replies(list, replies)
    local out, here = {}, {}
    for _, notification in ipairs(list) do
        local reply = replies[tostring(notification.id)]
        here[notification.id] = true
        out[#out + 1] = reply and reply.timestamp == notification.timestamp and reply or notification
    end
    for _, reply in pairs(replies) do
        if not here[reply.id] then
            local at = 1
            while out[at] and out[at].timestamp >= reply.timestamp do at = at + 1 end
            table.insert(out, at, reply)
        end
    end
    return out
end

-- What the popups choose from.
M.incoming = computed({ mantle.notifications, sent }, function(payload, replies)
    return with_replies(payload.feed, replies)
end, {})
-- What the panel lists and the bell counts.
M.history = computed({ mantle.notifications, leaving, M.answered, restored }, function(payload, going, replies, old)
    return util.filter(with_replies(util.concat(notifications.history(payload), old or {}), replies),
        function(notification) return not going[notifications.notification_key(notification)] end)
end, {})
M.count = M.history:map(function(list) return #list end)
M.dismissed = leaving:map(function(going)
    local count = 0
    for _ in pairs(going) do count = count + 1 end
    return count
end)

-- Which way the messages of a group go in the panel: up after a dismissal, down after an undo, "" at rest.
M.shifting = computed({ pulse(M.dismissed, theme.animation_ms + 100), M.can_undo },
    function(on, undoable) return on and (undoable and "up" or "down") or "" end, "")

M.shown_view = M.view:map(function(view) return view ~= "" and view or "weather" end)
-- The panel is open on another view, so what arrives is not seen: its time to pop up waits, and an urgent one
-- pops up over it.
M.elsewhere = computed({ ui_state.panel_showing("notifications"), M.shown_view }, function(showing, view)
    return showing and view ~= "messages"
end)
-- A bar panel hangs where the popups stand, so they wait. One in the middle or at the left leaves the corner free.
M.covered = computed({ ui_state.panel_open, ui_state.panel_kind, ui_state.panel_output, mantle.screens },
    function(open, kind, output, screens)
        if not open then return false end
        local box = geometry("panel-section-" .. kind):get()
        local screen = util.find(screens, function(item) return item.name == output end) or screens and screens[1]
        return not (screen and screen.width) or box.width > 0 and
            box.x + box.width + theme.spacing.lg > screen.width - theme.spacing.md - theme.notification_width
    end, false)
-- A second click on an open view goes back to the messages, or the idle view without any. Undo stays in reach after
-- Clear all.
function M.toggle_view(view)
    M.weather_day:set(0)
    M.month:set(0)
    M.view:set(M.shown_view:get() ~= view and view or (M.count:get() > 0 or M.can_undo:get()) and "messages" or
        idle_view())
end

-- Opens the panel on the messages.
function M.show_history()
    ui_state.open_from_bar("notifications")
    M.view:set("messages")
end

function M.finish_dismiss()
    if leave_timer then leave_timer:cancel() end
    if not M.can_undo:get() then return end
    M.can_undo:set(false)
    local going, replies = leaving:get(), {}
    for id, reply in pairs(M.answered:get()) do
        if not going[notifications.notification_key(reply)] then replies[id] = reply end
    end
    M.answered:set(replies)
    local function gone(notification) return going[notifications.notification_key(notification)] end
    notifications.dismiss(util.filter((mantle.notifications:get() or {}).feed, gone))
    drop_restored(gone)
end

local function arm_dismiss()
    if leave_timer then leave_timer:cancel() end
    leave_timer = timer(UNDO_MS, M.finish_dismiss)
end
-- A reload took the timer along.
if M.can_undo:get() then arm_dismiss() end

function M.dismiss(list)
    local going = M.can_undo:get() and leaving:get() or {}
    for _, notification in ipairs(list) do
        going = util.with(going, notifications.notification_key(notification), true)
    end
    leaving:set(going)
    M.can_undo:set(true)
    arm_dismiss()
end

function M.undo()
    leave_timer:cancel()
    M.can_undo:set(false)
    leaving:set({})
end

-- Prune departed notifications without writing unchanged maps.
local function prune(signal, live)
    local kept, changed = {}, false
    for key, value in pairs(signal:get()) do
        if live[key] then
            kept[key] = value
        else
            changed = true
        end
    end
    if changed then
        signal:set(kept)
    end
end

mantle.notifications:on_change(function(inbox)
    local ids, keys, groups = {}, {}, {}
    for _, notification in ipairs(util.concat(inbox and inbox.feed, restored:get() or {})) do
        ids[tostring(notification.id)] = true
        keys[notifications.notification_key(notification)] = true
        local group = notifications.group_key(notification)
        groups[group] = true
        -- The popups' card for arrivals while held.
        groups[group .. ":new"] = true
    end
    -- An app that quits takes its reply field along, and no callback reports the lost text.
    local drafted = draft:get().id
    if not util.find(inbox and inbox.feed, function(item) return item.id == drafted and item.has_reply end) then
        M.close_reply(drafted)
    end
    prune(M.expanded_messages, ids)
    prune(M.replying, ids)
    prune(M.popup_seen, keys)
    for _, reply in pairs(M.answered:get()) do keys[notifications.notification_key(reply)] = true end
    prune(leaving, keys)
    prune(M.expanded_groups, groups)
end)

-- Keeps the history on disk for the next start. Not before it has been read: that would empty it.
local saved
local function save()
    local inbox = mantle.notifications:get()
    if mantle.storage:get() == nil or inbox == nil then return end
    if not restored:get() then
        restored:set(notifications.restored(store.notifications_kept:get(), inbox.feed, os.time()))
    end
    local records = notifications.records(util.concat(notifications.history(inbox), restored:get() or {}))
    local keys = table.concat(util.map(records, function(record) return record.was end), " ")
    if keys ~= saved then
        saved = keys
        store:set("notifications_kept", records)
    end
end
mantle.notifications:on_change(save)
mantle.storage:on_change(function(_, previous) if previous == nil then save() end end)
restored:on_change(save)

-- Typed since the panel last opened or closed. A draft kept from before that holds nothing.
M.composing = state("notification_composing", false)

function M.set_reply_draft(id, text)
    -- A field reports its empty text as it takes the keys, which must not drop another message's draft.
    if text == "" and draft:get().id ~= id then return end
    M.composing:set(true)
    draft:set({ id = id, text = text or "" })
    -- Each keystroke renews the capped hold.
    mantle.notifications:hold_expiry(300)
end

function M.open_reply(id)
    M.replying:set(util.with(M.replying:get(), tostring(id), true))
end

-- Drops the draft along with the field.
function M.close_reply(id)
    if draft:get().id == id then
        draft:set({ id = 0, text = "" })
    end
    if M.replying:get()[tostring(id)] then M.replying:set(util.with(M.replying:get(), tostring(id), nil)) end
end

-- A draft being typed in the panel, or an open field on a popup, keeps the keyboard and holds the lists after the
-- pointer leaves. An expired popup takes its field along, so it holds nothing.
M.reply_pending = computed({ M.composing, M.reply_active_id, M.replying, mantle.notifications, ui_state.panel_open },
    function(composing, id, replying, inbox, panel_open)
        return util.find(inbox.feed, function(notification)
            return (composing and notification.id == id or replying[tostring(notification.id)])
                and (panel_open or not notification.expired)
        end) ~= nil
    end, false)

-- Whether the pointer is on the popups or the history; the two never overlap.
M.reading = state("notification_reading", false)
-- Being read or answered: nothing expires and the popups keep their order. The gap between two cards takes no pointer,
-- so crossing it must not let go.
local GAP_MS = 200
M.held = computed({ util.linger(M.reading, GAP_MS), M.reply_pending }, function(reading, pending)
    return reading or pending
end, false)
local unseen = computed({ M.elsewhere, M.covered }, function(elsewhere, covered) return elsewhere or covered end)
local waits = computed({ M.held, unseen }, function(held, hidden) return held or hidden end)
waits:on_change(function(on)
    mantle.notifications:hold_expiry(on and 300 or 0)
end)
-- The hold is capped: each arrival renews it.
mantle.notifications:on_change(function()
    if unseen:get() then mantle.notifications:hold_expiry(300) end
end)

-- Blank is a no-op: `reply` removes the notification either way.
function M.send_reply(id)
    if id == 0 or M.reply_ready_id:get() ~= id then
        return
    end
    local text, key = draft:get().text, tostring(id)
    local message = util.find(mantle.notifications:get().feed, function(notification) return notification.id == id end)
    if message then
        local copy = util.with(util.with(message, "answer", util.trim(text)), "actions", {})
        copy.has_reply, copy.has_default_action = false, false
        if ui_state.panel_is("notifications") then
            M.answered:set(util.with(M.answered:get(), key, copy))
            M.expanded_messages:set(util.with(M.expanded_messages:get(), key, nil))
            scroll("notification_feed"):scroll_to(0)
        else
            sent:set(util.with(sent:get(), key, copy))
            timer(SENT_MS, function() sent:set(util.with(sent:get(), key, nil)) end)
        end
    end
    mantle.notifications:reply(id, text)
    M.close_reply(id)
end

---@param settled? fun() Runs once the group has finished moving.
function M.toggle_group(key, settled)
    if group_timers[key] then
        group_timers[key]:cancel()
    end
    local groups, drafted = M.expanded_groups:get(), tostring(draft:get().id)
    -- An empty field left behind the fold would hold the popups.
    if groups[key] == true then M.replying:set({ [drafted] = M.replying:get()[drafted] }) end
    M.expanded_groups:set(util.with(groups, key, groups[key] == true and "closing" or true))
    group_timers[key] = timer(FOLD_MS, function()
        group_timers[key] = nil
        if M.expanded_groups:get()[key] == "closing" then
            M.expanded_groups:set(util.with(M.expanded_groups:get(), key, nil))
        end
        if settled then settled() end
    end)
end

---@param settled? fun() Runs once it has finished opening.
function M.toggle_message(id, settled)
    local messages, key = M.expanded_messages:get(), tostring(id)
    M.expanded_messages:set(util.with(messages, key, not messages[key]))
    if settled and not messages[key] then timer(FOLD_MS, settled) end
end

actions.add {
    id = "clear-notifications",
    name = "Clear notifications",
    icon = icons.bell_active,
    group = "System",
    at = 4,
    words = "dismiss",
    value = M.count:map(function(count) return count > 0 and tostring(count) or "None" end),
    run = function()
        local listed = M.history:get()
        if #listed == 0 then return "No notifications to clear" end
        M.dismiss(listed)
        return "Notifications cleared", { notifications = true }
    end,
}

return M

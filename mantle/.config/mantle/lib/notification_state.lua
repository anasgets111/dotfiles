-- Notification interaction state shared by history and popups.
local M = {}

local notifications = require("lib.notifications")
local util = require("lib.util")
local store = require("lib.store")
local idle = require("lib.idle")
local disclosure = require("lib.disclosure")
local ui_state = require("lib.ui_state")
local theme = require("config.theme")

-- The Supervisor is silent until a tier is set.
local SOUNDS = "/usr/share/sounds/freedesktop/stereo/"
mantle.notifications:set_sound("low", SOUNDS .. "message.oga")
mantle.notifications:set_sound("normal", SOUNDS .. "message.oga")
mantle.notifications:set_sound("critical", SOUNDS .. "bell.oga")
-- Discord plays its own message sound; ours on top doubles it.
mantle.notifications:set_app_muted("vesktop", true)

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

-- Opening is the moment to prune: a day-old normal entry is noise by then.
function M.open_history()
    local now = os.time()
    for _, notification in ipairs((mantle.notifications:get() or {}).feed or {}) do
        if notifications.stale(notification, now) then
            mantle.notifications:dismiss(notification.id)
        end
    end
    M.mark_popups_seen()
end

-- The panel's forecast and system detail; the feed gives up the room their open details measure.
M.forecast = {
    expanded = disclosure.state("weather_expanded_notifications", false),
    slot =
    "weather-toggle-notifications"
}
M.system = { expanded = disclosure.state("sysinfo_expanded_notifications", false), slot = "sysinfo-notifications" }

-- Tables keep dynamic notification IDs from growing the signal registry.
M.expanded_groups = disclosure.state("notification_expanded_groups", {})
-- Per-group collapse hold, keyed by group key so toggling one group never wakes closed siblings.
M.group_animating = disclosure.state("notification_group_animating", {})
M.expanded_messages = disclosure.state("notification_expanded_messages", {})
local group_timers = {}

-- One native field buffer; the ID keeps Send on A from sending B's draft.
local reply_draft_id = state("notification_reply_draft_id", 0)
local reply_draft = state("notification_reply_draft", "")
M.reply_active_id = computed({ reply_draft_id, reply_draft }, function(id, text)
    return text ~= "" and id or 0
end)
M.reply_ready_id = computed({ reply_draft_id, reply_draft }, function(id, text)
    return text:find("%S") and id or 0
end)

-- What a new reply field starts with: a closed panel or a folded group drops its fields, not the draft.
function M.reply_text(id)
    return computed({ reply_draft_id, reply_draft }, function(held, text) return held == id and text or "" end)
end

local function toggle_key(signal, key)
    signal:set(util.with(signal:get(), key, not signal:get()[key]))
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
    for _, notification in ipairs((inbox and inbox.feed) or {}) do
        ids[tostring(notification.id)] = true
        keys[notifications.notification_key(notification)] = true
        local group = notifications.group_key(notification)
        groups[group] = true
        -- The popups' card for arrivals while held.
        groups[group .. ":new"] = true
    end
    -- An app that quits takes its reply field along, and no callback reports the lost text.
    local drafted = reply_draft_id:get()
    if not util.find(inbox and inbox.feed, function(item) return item.id == drafted and item.has_reply end) then
        M.clear_reply(drafted)
    end
    prune(M.expanded_messages, ids)
    prune(M.popup_seen, keys)
    prune(M.expanded_groups, groups)
    prune(M.group_animating, groups)
end)

-- Typed since the panel last opened or closed. A draft kept from before that holds nothing.
M.composing = state("notification_composing", false)

function M.set_reply_draft(id, text)
    M.composing:set(true)
    reply_draft_id:set(id)
    reply_draft:set(text or "")
    -- Each keystroke renews the capped hold.
    mantle.notifications:hold_expiry(300)
end

function M.clear_reply(id)
    if reply_draft_id:get() == id then
        reply_draft_id:set(0)
        reply_draft:set("")
    end
end

-- A draft being typed in the panel or on a popup keeps the keyboard and holds the lists after the
-- pointer leaves. An expired popup takes its field along, so it holds nothing.
M.reply_pending = computed({ M.composing, M.reply_active_id, mantle.notifications, ui_state.panel_open },
    function(composing, id, inbox, panel_open)
        return composing and id ~= 0
            and util.find(inbox.feed, function(notification)
                return notification.id == id and (panel_open or not notification.expired)
            end) ~= nil
    end, false)

-- Whether the pointer is on the popups or the history; the two never overlap.
M.reading = state("notification_reading", false)
-- Being read or answered: nothing expires and the popups keep their order.
M.held = computed({ M.reading, M.reply_pending }, function(reading, pending) return reading or pending end, false)
M.held:on_change(function(held)
    mantle.notifications:hold_expiry(held and 300 or 0)
end)

-- Blank is a no-op: `reply` removes the notification either way.
function M.send_reply(id)
    if id == 0 or M.reply_ready_id:get() ~= id then
        return
    end
    mantle.notifications:reply(id, reply_draft:get())
    M.clear_reply(id)
end

---@param settled? fun() Runs once the group has finished moving.
function M.toggle_group(key, settled)
    if group_timers[key] then
        group_timers[key]:cancel()
    end
    M.group_animating:set(util.with(M.group_animating:get(), key, true))
    group_timers[key] = timer(theme.animation_ms + 32, function()
        group_timers[key] = nil
        if M.group_animating:get()[key] then
            M.group_animating:set(util.with(M.group_animating:get(), key, nil))
        end
        if settled then settled() end
    end)
    toggle_key(M.expanded_groups, key)
end

function M.toggle_message(id)
    toggle_key(M.expanded_messages, tostring(id))
end

return M

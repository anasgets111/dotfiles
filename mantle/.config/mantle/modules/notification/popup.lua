-- The newest messages stacked in one corner, on one surface rather than one per card.
-- `components/notification_card.lua` draws them; this file owns placement, keyboard mode and the
-- expiry hold.
local theme = require("config.theme")
local notifications = require("lib.notifications")
local notification_state = require("lib.notification_state")
local idle = require("lib.idle")
local util = require("lib.util")
local notification_card = require("components.notification_card")
local cell = require("components.cell")
local glyph = require("components.glyph")
local icons = require("config.icons")

-- The feed carries up to 200, too many for a screen; the rest belong one click away in history.
local MAX_CARDS = 4

-- The engine never expires a critical card. After this long unread it retires to the top of history,
-- red and counted, instead of holding the corner.
local CRITICAL_POPUP_SECONDS = 60

local HOVER = hover("notification_stack_region")
local FEED = "notification_popups"
local ALARM = "notification_alarm"

-- Notification id to its place when the pointer or a draft took hold of the stack. By id, so a
-- progress update that replaces its content keeps its place.
local held_places = state("notification_popup_held", {})

-- Keys of the last cards shown, so one filling a freed place enters at once.
local on_screen = {}
-- And of those on show before the last change: this runs again without one, and whoever is entering keeps its turn.
local before = {}

-- The newest unseen cards. One signal, so `visible` and the list cannot disagree. A closing panel still
-- covers the corner.
local visible_groups = computed(
    { mantle.notifications, notification_state.popup_seen, util.linger(notification_state.covered, theme.animation_ms),
        mantle.lock, mantle.applications, notification_state.sharing, held_places,
        util.linger(notification_state.elsewhere, theme.animation_ms), notification_state.incoming },
    function(service, seen, covered, lock, applications, is_sharing, places, elsewhere, incoming)
        -- A panel can hang over this corner, and a popup over the lock screen is readable without a
        -- password. Neither marks the card seen, so it returns; its countdown waits under a panel.
        -- An urgent one does not wait for the clock panel's other views.
        if covered and not elsewhere or lock.active then
            on_screen = {}
            return {}
        end
        -- Expiry, history's seen set and DND each drop a card here; none removes it from history.
        -- A screen capture is DND for its length.
        local dnd = service.dnd or is_sharing or elsewhere
        local unseen = {}
        for _, notification in ipairs(incoming) do
            local quiet = dnd and notification.urgency ~= "critical"
            if not notification.expired and not quiet
                and not seen[notifications.notification_key(notification)] then
                unseen[#unseen + 1] = notification
            end
        end
        -- Arrivals wait on cards of their own below what is held, the latest last, so nothing changes
        -- under the pointer. They come on top of the limit: a full stack must not hide an alarm.
        local all, fresh = notifications.group_held(unseen, applications, places)
        local shown, count = {}, math.min(#all, MAX_CARDS)
        for _, group in ipairs(all) do shown[group.key] = true end
        local arrived = notifications.group_notifications(fresh, applications)
        local age = {}
        for index, notification in ipairs(fresh) do age[notification.id] = index end
        table.sort(arrived, function(left, right)
            return age[left.items[#left.items].id] > age[right.items[#right.items].id]
        end)
        for index, group in ipairs(arrived) do
            if shown[group.key] then group.key = group.key .. ":new" end
            table.insert(all, count + index, group)
        end
        -- The lowest one stands for them all: once it shows, so did the others on the way down.
        local alarms, alarm = 0, nil
        for _, group in ipairs(arrived) do
            if group.urgency == "critical" then alarms, alarm = alarms + #group.items, group end
        end
        if alarm then alarm.alarms = alarms end
        -- Those on show make room first.
        local keys, same = {}, true
        for index = 1, count + #arrived do
            keys[all[index].key] = true
            same = same and on_screen[all[index].key] ~= nil
        end
        for key in pairs(on_screen) do same = same and keys[key] ~= nil end
        if not same then before, on_screen = on_screen, keys end
        local turn = next(before) and 1 or 0
        for index = 1, count + #arrived do
            local group = all[index]
            if not before[group.key] then turn = turn + 1 end
            -- Only ranked groups show. `turn` staggers those that enter together.
            group.rank, group.turn = index, math.max(turn, 1)
        end
        return all
    end,
    {}
)

notification_state.held:on_change(function(held)
    held_places:set(held and notifications.places(visible_groups:get()) or {})
    if not held then
        scroll(FEED):scroll_to(0)
    end
end)

-- Beside the open clock panel instead of over it: the panel's width and its room to the screen's edge.
local BESIDE = theme.notification_panel_width + theme.spacing.sm + theme.spacing.xl
-- Follows the panel only while there are cards, so the last ones leave from where they are, and the first of a new
-- stack enters in its place. Back only once the panel has closed, or they would cross it.
-- A `translate`: the surface keeps its size.
local beside = false
local place = computed({ visible_groups, notification_state.elsewhere, notification_state.covered },
    function(groups, elsewhere, covered)
        if #groups > 0 and (elsewhere or not covered) then beside = elsewhere end
        return { x = beside and -BESIDE or 0 }
    end, { x = 0 })
-- Two frames late: a new stack has no place to glide from.
local glides = delay(visible_groups:map(function(groups) return #groups > 0 end), 32)

local moving = notification_state.moving("notification_popup_way", visible_groups, theme.notification_slide_ms)
local changing = pulse(visible_groups:map(function(groups)
    return table.concat(util.map(groups, function(group) return notifications.notification_key(group.items[1]) end), " ")
end), theme.motion.resize.duration + 32)

-- A critical arrival waiting past the bottom edge of a tall held stack, where nobody would see it.
local buried_alarm = computed({ visible_groups, geometry(ALARM), geometry(FEED .. "-view") }, function(groups, box, view)
    local alarm = util.find(groups, function(group) return group.alarms end)
    -- Zero height: too far down for the list to have built it.
    return alarm and (box.height == 0 or box.y + box.height > view.y + view.height + 1) and alarm or nil
end)
local alarm_hover = hover("notification-alarm-bar")
local alarm_bar = row {
    width = "fill",
    align_v = "end",
    spacing = theme.spacing.sm,
    padding = theme.spacing.md,
    radius = theme.radius.md,
    hover = alarm_hover,
    background = util.choose(alarm_hover, theme.mix(theme.POP, theme.RED, 0.36), theme.mix(theme.POP, theme.RED, 0.28)),
    animate = { background = theme.motion.hover },
    visible = buried_alarm:map(function(alarm) return alarm ~= nil end),
    on_click = function(_, mouse_button)
        local alarm = buried_alarm:get()
        if mouse_button == "left" and alarm then
            local function show() scroll(FEED):reveal(alarm.rank) end
            show()
            -- Several from one app open too, and are shown again at their full height.
            if #alarm.items > 1 and notification_state.expanded_groups:get()[alarm.key] ~= true then
                notification_state.toggle_group(alarm.key, show)
            end
        end
    end,
    children = {
        glyph(icons.warning, theme.RED, theme.icon.sm, { align_v = "center" }),
        cell(buried_alarm:map(function(alarm)
                return util.bold(not alarm and "" or alarm.alarms > 1 and string.format("%d urgent alerts", alarm.alarms)
                    or alarm.items[1].summary or "")
            end), theme.FG,
            theme.font.sm, { width = "fill", align_v = "center", max_lines = 1 }),
        glyph(icons.chevron_down, theme.FG, theme.icon.sm, { align_v = "center" }),
    },
}

-- Seconds each critical one has been on show: a panel, the lock, a dark screen and a held stack do not count.
local shown_for = {}

-- Once a second. A held stack is being read or answered, so it waits like the expiry hold does.
mantle.clock:on_change(function()
    if notification_state.held:get() or idle.blanked:get() then
        return
    end
    for _, group in ipairs(visible_groups:get()) do
        for _, notification in ipairs(group.rank and group.urgency == "critical" and group.items or {}) do
            local key = notifications.notification_key(notification)
            shown_for[key] = (shown_for[key] or 0) + 1
            if shown_for[key] > CRITICAL_POPUP_SECONDS then
                shown_for[key] = nil
                notification_state.hide_popup(notification)
            end
        end
    end
end)

return panel {
    id = "notification_area",
    -- One instance, on the output the compositor picks at each show.
    output = "active",
    layer = "overlay",
    anchor = { top = true, bottom = true, right = true },
    margin = { top = theme.bar_height + theme.spacing.md, right = theme.spacing.md, bottom = theme.spacing.md },
    width = theme.notification_width + BESIDE,
    -- As with the bar panels, keep the surface stable: Hyprland stretches buffers during layer resizes.
    height = "fill",
    -- Held past the last card, since hiding the surface would skip its exit.
    visible = util.linger(visible_groups:map(function(shown)
        return #shown > 0
    end), theme.notification_slide_ms),
    -- Bound, not constant: niri focuses an `on_demand` surface on map, which would steal the
    -- keyboard on every notification. `on_demand` because a small surface has no outside click to
    -- release `exclusive`; niri focuses it on the click, so hover arms the binding first, and a
    -- pending draft holds it after the pointer leaves.
    keyboard_interactivity = computed({ HOVER, notification_state.reply_pending }, function(hovered, pending)
        return (hovered or pending) and "on_demand" or "none"
    end),
    child = row { width = "fill", height = "fill", align_h = "end", children = { rect {
        width = theme.notification_width,
        height = "fill",
        translate = place,
        animate = glides:map(function(on) return on == true and { translate = theme.motion.resize } or {} end),
        -- Only the cards take input; clicks beside them reach the desktop.
        -- One region for the stack: per-card regions would order enter/leave against each other and
        -- release a hold just acquired.
        hover = HOVER,
        on_hover = function(hovered)
            notification_state.reading:set(hovered)
        end,
        children = {
            list {
                width = "fill",
                spacing = theme.spacing.sm,
                -- The whole surface, not the cards' height: a viewport cuts cards still moving past it.
                height = "fill",
                scroll = scroll(FEED),
                geometry = geometry(FEED .. "-view"),
                animate = { scroll = theme.scroll_ease },
                items = visible_groups:map(function(groups)
                    return util.filter(groups, function(group) return group.rank ~= nil end)
                end),
                each = function(group)
                    return notification_card(group, notification_state,
                        { feed = FEED, box = group.alarms and ALARM or nil, moving = moving, changing = changing })
                end,
                key = function(group)
                    return group.key
                end,
            },
            alarm_bar,
        },
    } } },
}

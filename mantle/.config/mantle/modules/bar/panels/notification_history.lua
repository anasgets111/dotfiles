-- The clock's panel: the system's readings, the weather and the month at the top, then a room for the messages, the
-- month, the weather or the system, and Do Not Disturb under it. The messages take what they need up to
-- `clock_feed_height`; the other three share one height.
local theme = require("config.theme")
local util = require("lib.util")
local disclosure = require("lib.disclosure")
local icons = require("config.icons")
local notifications = require("lib.notifications")
local ui = require("lib.notification_state")
local fade = require("components.fade")
local panel_header = require("components.panel_header")
local panel_empty_state = require("components.panel_empty_state")
local action_button = require("components.action_button")
local notification_card = require("components.notification_card")
local clock_masthead = require("modules.bar.panels.clock_masthead")
local calendar = require("modules.bar.panels.minimal_calendar")
local weather = require("modules.bar.panels.weather")
local clock_dnd = require("modules.bar.panels.clock_dnd")
local system_info = require("modules.bar.panels.system_info")
local actions = require("lib.actions")
local ui_state = require("lib.ui_state")

local KIND = "notifications"
local FEED = "notification_feed"

-- ## Messages
-- The list as it stood when the pointer or a draft took hold of it. Arrivals wait for the release,
-- counted over the list, so rows never shift while one is being read or answered.
local held_places = state("notification_history_held", {})

-- `mantle.applications` supplies desktop-file names and icons.
local feed = computed({ ui.history, mantle.applications, held_places }, function(list, applications, places)
    local groups, waiting = notifications.group_held(list, applications, places)
    return { groups = groups, waiting = waiting }
end, { groups = {}, waiting = {} })
local groups = feed:map(function(shown) return shown.groups end)
local waiting = feed:map(function(shown) return shown.waiting end)

ui_state.panel_showing(KIND):on_change(function(showing)
    if showing then ui.open_history() else ui.finish_dismiss() end
    ui.composing:set(false)
    if showing then return end
    -- Answered ones leave with the panel, not during its fade: the bell counts what is left.
    timer(theme.motion.close.duration, function()
        if not ui_state.panel_is(KIND) then ui.answered:set({}) end
    end)
end)

-- Seen once the list goes, to another view or with the panel. What comes in under another view is not.
computed({ ui_state.panel_showing(KIND), ui.shown_view }, function(showing, view)
    return showing and view == "messages"
end):on_change(function(listed)
    if not listed then ui.mark_popups_seen(waiting:get()) end
end)

ui.held:on_change(function(held)
    held_places:set(held and notifications.places(groups:get()) or {})
end)

local function clear_all()
    -- Not what waits behind "Show N new".
    local shown = {}
    for _, group in ipairs(groups:get()) do shown = util.concat(shown, group.items) end
    ui.dismiss(shown)
end

-- Arrivals join on top. The answered message keeps its place at the head of its own group, open to
-- show what joined it right below: its field, and the text in it, live only as long as its node.
local function show_new()
    local places, draft = held_places:get(), ui.reply_active_id:get()
    local all = notifications.group_notifications(ui.history:get(), mantle.applications:get())
    local answered = util.find(all, function(group)
        return util.find(group.items, function(notification) return notification.id == draft end)
    end)
    if answered then
        local kept, joined = notifications.split_held(answered.items, places)
        answered.items = util.concat(util.concat({ kept[1] }, joined), { table.unpack(kept, 2) })
        if #joined > 0 then ui.expanded_groups:set(util.with(ui.expanded_groups:get(), answered.key, true)) end
    end
    held_places:set(notifications.places(all))
    scroll(FEED):scroll_to(0)
end

local TITLE = theme.control.md + theme.spacing.sm
local ROOM = theme.clock_feed_height - TITLE
local LINE = theme.line_height(theme.font.sm)
-- As a message with one line of words. An empty list is as tall, so the panel stands still as the last one goes.
local LEAST = theme.notification_app_icon + LINE + theme.spacing.sm * 2
-- Letters that never fit one line.
local LONG = 70
-- A name as tall as its icon, over its words beside a picture, over a reply. `unfolding` stands for an opened one
-- until it has been drawn whole. The `first` row shows two lines and its buttons.
-- `lead` is the open group it heads, whose title may take a second line.
local function message_height(notification, critical, unfolding, lead, first)
    local key = tostring(notification.id)
    local letters = 0
    for _, span in ipairs(notification.body) do letters = letters + #(span.text or "") end
    -- Certain by its length, until the row has been drawn and says so.
    local lines = letters == 0 and 0 or
        first and (letters > LONG or elided("notification-second-history-" .. key):get()) and 2 or
        1
    local actions = first and #notification.actions + (notification.has_reply and 1 or 0) or 0
    local buttons = math.ceil(actions / (actions > 3 and 2 or 3))
    local pictured = notification.image_path or
        util.find(notification.body, function(span) return span.kind == "image" end)
    local height = theme.notification_app_icon + (notification.answer and LINE or 0) + theme.spacing.sm * 2
        + (pictured and theme.notification_picture or lines * LINE)
        + (buttons > 0 and theme.spacing.sm + buttons * (theme.control.sm + theme.spacing.xs) - theme.spacing.xs or 0)
    local opened = ui.expanded_messages:get()[key]
    if lead or opened then
        local drawn = geometry("notification-box-history-" .. key):get().height
        local settled = (not opened or ui.unfolded_messages:get()[key])
            and (not lead or ui.unfolded_groups:get()[lead] == true)
        height = math.max(height, settled and math.ceil(drawn) or unfolding)
    end
    return height + (critical and theme.spacing.sm or 0)
end
local function group_height(list, unfolding)
    return function(group)
        local height, count = 0, #group.items
        local open = count > 1 and ui.expanded_groups:get()[group.key] == true
        for index = 1, open and count or 1 do
            height = height + message_height(group.items[index], group.urgency == "critical", unfolding,
                open and index == 1 and group.key or nil,
                index == 1 and group == list[1])
        end
        return height
    end
end
-- The list's least and most height, apart only while a message unfolds. Set, not left to the content: that
-- closes up at once, before the rows do. It ends inside a row while more follow; with anything open it may cut
-- anywhere.
local bounds = computed({ groups, ui.expanded_messages, ui.expanded_groups, ui.unfolded_messages, ui.unfolded_groups },
    function(list, messages, open)
        local opened = next(open)
        for _, on in pairs(messages) do opened = opened or on end
        local function total(unfolding)
            return opened and math.min(ROOM, util.fit_height(list, math.huge, 0, group_height(list, unfolding)))
                or util.fit_height(list, ROOM, 0, group_height(list, unfolding), theme.list_peek)
        end
        return { least = total(0), most = total(ROOM) }
    end)
local moving = ui.moving("notification_row_way", groups, theme.motion.hover + theme.motion.resize.duration + 32)
-- After a dismissal it waits, like the rows, for the one that fades.
local after_fade = util.with(theme.motion.resize, "delay", theme.motion.hover)
local list_motion = util.choose(util.is(moving, "up"), after_fade, theme.motion.resize)

-- The first card shows its buttons. One that moves up there waits until the rows are at rest: a fold among sliding
-- rows pushes the next one out of sight.
local rising = state("notification_history_rising", "")
local rise_timer
groups:on_change(function(now, before)
    local first, was = now[1], before and before[1]
    if not (first and was) or #now >= #before or first.key == was.key then return end
    rising:set(first.key)
    if rise_timer then rise_timer:cancel() end
    rise_timer = timer(theme.motion.hover + theme.motion.resize.duration + 32, function() rising:set("") end)
end)
if rising:get() ~= "" then rising:set("") end
local function leads(key)
    return computed({ groups, rising }, function(list, late)
        return list[1] ~= nil and list[1].key == key and late ~= key
    end)
end

local content = geometry(FEED .. "-content")
local empty = util.is(ui.count, 0)
-- Made as the last row goes, and fades in once that has faded.
local caught_up = panel_empty_state("All caught up", true, { icon = icons.check_circle })
caught_up.min_height = LEAST
caught_up.opacity = 1
caught_up.animate = {
    opacity = { duration = theme.motion.hover, delay = theme.motion.hover, from = 0 },
    exit = { duration = theme.motion.tooltip_close, opacity = 0 },
}
local header = panel_header {
    title = computed({ ui.count, ui.can_undo, ui.dismissed }, function(count, undoable, gone)
        return undoable and gone .. " cleared" or count == 0 and "Notifications"
            or count == 1 and "1 notification" or count .. " notifications"
    end),
    bottom = theme.spacing.sm,
    trailing = {
        action_button(waiting:map(function(list) return string.format("Show %d new", #list) end), show_new,
            "notification-show-new", { tone = "selected", visible = waiting:map(function(list) return #list > 0 end) }),
        action_button("Undo", ui.undo, "notification-undo", { visible = ui.can_undo }),
        action_button("Clear all", clear_all, "notification-clear-all", {
            -- Kept while Undo shows, which would else take its place under a second click.
            visible = computed({ empty, ui.can_undo }, function(none, undoable) return not none or undoable end),
            disabled = empty,
        }),
    },
}
-- As tall without its buttons.
header.min_height = theme.control.md
local messages = column {
    width = "fill",
    -- Same hold as the popup. The regions are separate because the two surfaces never overlap.
    hover = hover("notification_history_region"),
    on_hover = function(hovered)
        ui.reading:set(hovered)
    end,
    children = {
        header,
        rect { width = "fill", children = {
            fade(column {
                width = "fill",
                min_height = bounds:map(function(room) return room.least end),
                max_height = bounds:map(function(room) return room.most end),
                scroll = disclosure.scroll(FEED),
                animate = list_motion:map(function(motion)
                    return { scroll = theme.scroll_ease, min_height = motion, max_height = motion }
                end),
                children = { list {
                    width = "fill",
                    geometry = content,
                    items = groups,
                    each = function(group)
                        return notification_card(group, ui,
                            {
                                scope = "history",
                                feed = FEED,
                                moving = moving,
                                first = leads(group.key),
                            })
                    end,
                    key = function(group) return group.key end,
                } },
            }, { name = FEED, content = content:map(function(rect) return rect.height end) }),
            rect { width = "fill", children = empty:map(function(on) return { on and caught_up or nil } end) },
        } },
    },
}

-- ## Panel
local views = { messages = messages, month = calendar, weather = weather.view, system = system_info.view }
for name, view in pairs(views) do
    view.id = "clock-view-" .. name
    view.opacity = 1
    view.animate = {
        -- As the one before it goes, so their words never cross and the room is never bare.
        opacity = { duration = theme.motion.hover, delay = theme.motion.tooltip_close // 2, from = 0 },
        exit = { duration = theme.motion.tooltip_close, opacity = 0 },
    }
end

local listing = util.is(ui.shown_view, "messages")
local function room_height(bound)
    return computed({ listing, bounds }, function(on, list)
        return on and TITLE + math.max(LEAST, list[bound]) or theme.clock_view_height
    end)
end

-- Its other views are set after the open, which folds everything.
local function open_at(view)
    return function(query)
        ui_state.open_from_bar(KIND)
        if view == "messages" then return end
        ui.view:set(view)
        ui.weather_day:set(view == "weather" and query:lower():find("tomorrow", 1, true) and 1 or 0)
    end
end
for _, view in ipairs({
    { at = 3, id = "messages", name = "Notifications", icon = icons.bell_active,   words = "alerts, do not disturb" },
    { at = 6, id = "weather",  name = "Weather",       icon = icons.weather_cloud, words = "forecast, tomorrow, rain, temperature, sun, wind" },
    { at = 7, id = "system",   name = "System",        icon = icons.cpu,           words = "cpu, processor, graphics, memory, ram, disk, drives, network, download, upload, temperature, apps" },
    { at = 8, id = "month",    name = "Calendar",      icon = icons.calendar,      words = "clock, date, month, day" },
}) do
    actions.add {
        id = "clock-" .. view.id,
        name = view.name,
        icon = view.icon,
        group = "",
        at = view.at,
        kind = "panel",
        words = view.words,
        run = open_at(view.id),
    }
end

return {
    kind = KIND,
    width = theme.notification_panel_width,
    keyboard = "on_demand",
    spacing = 0,
    body = {
        clock_masthead,
        rect {
            width = "fill",
            min_height = room_height("least"),
            max_height = room_height("most"),
            animate = computed({ listing, list_motion }, function(on, motion)
                local ease = on and motion or theme.motion.resize
                return { min_height = ease, max_height = ease }
            end),
            -- Cut at the foot while it closes up; the weather's curve and days reach past the sides.
            clip = "box",
            margin = { top = theme.spacing.md, left = -theme.spacing.lg, right = -theme.spacing.lg },
            padding = { left = theme.spacing.lg, right = theme.spacing.lg },
            children = ui.shown_view:map(function(name) return { views[name] } end),
        },
        clock_dnd,
    },
}

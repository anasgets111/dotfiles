-- The clock's panel: today and the weather at the top, then one room of one height for the messages, the
-- month, the weather or the system, and Do Not Disturb and System under it.
local theme = require("config.theme")
local util = require("lib.util")
local disclosure = require("lib.disclosure")
local icons = require("config.icons")
local notifications = require("lib.notifications")
local ui = require("lib.notification_state")
local store = require("lib.store")
local cell = require("components.cell")
local glyph = require("components.glyph")
local fade = require("components.fade")
local panel_header = require("components.panel_header")
local panel_empty_state = require("components.panel_empty_state")
local action_button = require("components.action_button")
local notification_card = require("components.notification_card")
local clock_masthead = require("modules.bar.panels.clock_masthead")
local calendar = require("modules.bar.panels.minimal_calendar")
local weather = require("modules.bar.panels.weather")
local system_info = require("modules.bar.panels.system_info")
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
    if showing then
        ui.open_history()
    else
        ui.mark_popups_seen(waiting:get())
        ui.finish_dismiss()
    end
    ui.composing:set(false)
end)

ui.held:on_change(function(held)
    held_places:set(held and notifications.places(groups:get()) or {})
end)

local function clear_all()
    ui.dismiss(ui.history:get())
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

-- Over the list, so showing up moves no row.
local new_pill = rect {
    align_h = "center",
    background = theme.POP,
    radius = theme.radius.md,
    visible = waiting:map(function(list) return #list > 0 end),
    opacity = 1,
    animate = { opacity = { duration = theme.animation_ms, from = 0 } },
    children = { action_button(waiting:map(function(list) return string.format("Show %d new", #list) end), show_new,
        "notification-show-new", { size = "small", glyph = icons.chevron_up }) },
}

local ROOM = theme.clock_view_height - theme.control.md - theme.spacing.sm
local LINE = math.ceil(theme.font.sm * 1.375)
-- A name over a line of words, a reply under them, an urgent one's gap and a group's fold.
local function group_height(group)
    local lead = group.items[1]
    local lines = 1 + (#lead.body > 0 and 1 or 0) + (ui.answered:get()[tostring(lead.id)] and 1 or 0)
    return math.max(theme.notification_app_icon, LINE * lines) + theme.spacing.sm * 2
        + (group.urgency == "critical" and theme.spacing.sm or 0)
        + (#group.items > 1 and theme.control.sm + theme.spacing.xs or 0)
end
-- Ends inside a row while more follow; with anything open the list takes the whole room and may cut anywhere.
local list_height = computed({ groups, ui.expanded_messages, ui.expanded_groups }, function(list, messages, open)
    if next(open) then return ROOM end
    for _, on in pairs(messages) do
        if on then return ROOM end
    end
    -- All of it: the limit stays put, so only the rows move as some leave.
    if util.fit_height(list, math.huge, 0, group_height) <= ROOM then return ROOM end
    return util.fit_height(list, ROOM, 0, group_height, theme.list_peek)
end)

local content = geometry(FEED .. "-content")
local empty = util.is(ui.count, 0)
local messages = column {
    width = "fill",
    -- Same hold as the popup. The regions are separate because the two surfaces never overlap.
    hover = hover("notification_history_region"),
    on_hover = function(hovered)
        ui.reading:set(hovered)
    end,
    children = {
        panel_header {
            title = computed({ ui.count, ui.can_undo, ui.dismissed }, function(count, undoable, gone)
                return undoable and gone .. " dismissed" or count == 1 and "1 notification" or count .. " notifications"
            end),
            bottom = theme.spacing.sm,
            trailing = {
                action_button("Undo", ui.undo, "notification-undo", { visible = ui.can_undo }),
                action_button("Clear all", clear_all, "notification-clear-all", { visible = util.choose(empty, false, true) }),
            },
        },
        rect { width = "fill", children = {
            fade(column {
                width = "fill",
                max_height = list_height,
                scroll = disclosure.scroll(FEED),
                animate = { scroll = theme.scroll_ease, max_height = theme.motion.resize },
                children = { list {
                    width = "fill",
                    geometry = content,
                    items = groups,
                    each = function(group) return notification_card(group, ui, { scope = "history", feed = FEED }) end,
                    key = function(group) return group.key end,
                } },
            }, { name = FEED, content = content:map(function(rect) return rect.height end) }),
            new_pill,
            rect { width = "fill", height = ROOM, visible = empty, children = {
                panel_empty_state("All caught up", true, { icon = icons.check_circle }),
            } },
        } },
    },
}

-- ## Do Not Disturb
-- One choice over two settings: DND itself, and the rule that mutes popups while the screen is shared.
local DND = { { "off", "Off" }, { "sharing", "While sharing" }, { "on", "On" } }
local dnd = computed({ mantle.notifications, store.notifications_dnd_while_sharing }, function(payload, sharing)
    return payload.dnd and "on" or sharing and "sharing" or "off"
end, "sharing")
local menu_open = disclosure.state("clock_dnd_menu", false)

local function set_dnd(mode)
    mantle.notifications:set_dnd(mode == "on")
    -- "On" keeps the sharing rule for when it is turned off again.
    if mode ~= "on" then
        store:set("notifications_dnd_while_sharing", mode == "sharing")
    end
    menu_open:set(false)
end

local dnd_menu = column {
    align_v = "end",
    width = theme.control_width_lg * 4,
    margin = { bottom = theme.control.md + theme.spacing.xs },
    padding = theme.spacing.xs,
    radius = theme.radius.md,
    background = theme.POP,
    shadows = { { color = theme.with_opacity(theme.CRUST, 0.6), blur = theme.spacing.xl, offset = { x = 0, y = theme.spacing.sm } } },
    visible = menu_open,
    opacity = 1,
    animate = { opacity = { duration = theme.motion.tooltip_open, from = 0 } },
    children = util.map(DND, function(choice)
        local hovered = hover("clock-dnd-" .. choice[1])
        local chosen = util.is(dnd, choice[1])
        return row {
            width = "fill",
            height = theme.control.md,
            padding = { left = theme.spacing.sm, right = theme.spacing.sm },
            radius = theme.radius.sm,
            hover = hovered,
            background = util.choose(hovered, theme.FILL_HOVER, theme.CLEAR),
            animate = { background = theme.motion.hover },
            on_click = util.on_left(function() set_dnd(choice[1]) end),
            children = {
                cell(choice[2], util.choose(chosen, theme.ACCENT, theme.FG), theme.font.sm, { width = "fill", align_v = "center" }),
                glyph(icons.check, theme.ACCENT, theme.icon.sm, { align_v = "center", visible = chosen }),
            },
        }
    end),
}

local function foot_button(slot, width, selected, on_activate, children)
    local hovered = hover(slot)
    return row {
        width = width,
        height = theme.control.md,
        padding = { left = theme.spacing.md, right = theme.spacing.md },
        spacing = theme.spacing.sm,
        radius = theme.radius.md,
        align_h = "center",
        hover = hovered,
        background = computed({ selected, hovered }, function(on, hot)
            return on and theme.ACCENT_LIGHT or hot and theme.FILL_HOVER or theme.FILL
        end),
        animate = { background = theme.motion.hover },
        on_click = util.on_left(on_activate),
        children = children,
    }
end

local system_open = util.is(ui.shown_view, "system")
local system_ink = util.choose(system_open, theme.ACCENT, theme.FG)
local foot = row {
    width = "fill",
    spacing = theme.spacing.sm,
    margin = { top = theme.spacing.lg },
    children = {
        foot_button("clock-dnd", "fill", false, function() menu_open:set(not menu_open:get()) end, {
            glyph(icons.bell_off, theme.FG, theme.icon.sm, { align_v = "center" }),
            cell("Do Not Disturb", theme.FG, theme.font.sm, { align_v = "center" }),
            cell(dnd:map(function(mode)
                return util.find(DND, function(choice) return choice[1] == mode end)[2]
            end), theme.DIM, theme.font.sm, { width = "fill", align = "end", align_v = "center" }),
            glyph(icons.chevron_down, theme.DIM, theme.icon.sm, { align_v = "center" }),
        }),
        foot_button("clock-system", (theme.notification_panel_width - theme.spacing.lg * 2) * 0.345, system_open,
            function() ui.toggle_view("system") end, {
                -- Says from any view that something runs hot or full.
                glyph(icons.cpu, computed({ system_info.faults, system_ink }, function(list, ink)
                    return list[1] and list[1].color or ink
                end), theme.icon.sm, { align_v = "center" }),
                cell("System", system_ink, theme.font.sm, { bold = system_open, align_v = "center" }),
            }),
    },
}

-- ## Panel
local views = { messages = messages, month = calendar.view, weather = weather.view, system = system_info.view }
for name, view in pairs(views) do
    view.id = "clock-view-" .. name
    view.opacity = 1
    view.animate = {
        opacity = { duration = theme.motion.resize.duration, from = 0 },
        exit = { duration = theme.motion.tooltip_close, opacity = 0 },
    }
end

return {
    kind = KIND,
    width = theme.notification_panel_width,
    keyboard = "on_demand",
    spacing = 0,
    body = { rect { width = "fill", children = {
        column { width = "fill", children = {
            clock_masthead,
            rect {
                width = "fill",
                height = theme.clock_view_height,
                margin = { top = theme.spacing.md },
                children = ui.shown_view:map(function(name) return { views[name] } end),
            },
            foot,
        } },
        -- Under the menu: a click beside it only closes it.
        rect { width = "fill", height = "fill", visible = menu_open, on_click = function() menu_open:set(false) end },
        dnd_menu,
    } } },
}

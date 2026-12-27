-- The clock's panel: you and the date under the sky outside with the weather at its foot, do not
-- disturb, system, then the sectioned history feed and its Clear all.
local theme = require("config.theme")
local util = require("lib.util")
local icons = require("config.icons")
local notifications = require("lib.notifications")
local ui = require("lib.notification_state")
local store = require("lib.store")
local section_header = require("components.section_header")
local panel_header = require("components.panel_header")
local panel_empty_state = require("components.panel_empty_state")
local segmented = require("components.segmented")
local action_button = require("components.action_button")
local notification_card = require("components.notification_card")
local weather = require("lib.weather")
local identity = require("lib.identity")
local system_info = require("modules.bar.indicators.system_info")
local weather_widget = require("modules.bar.indicators.weather")
local ui_state = require("lib.ui_state")

local KIND = "notifications"
local FEED = "notification_feed"
local END = "notification_feed_end"

-- One radio over two settings: DND itself, and the rule that mutes popups while the screen is shared.
local DND_LABELS = { off = "Off", sharing = "While sharing", on = "On" }
local dnd_mode = computed({ mantle.notifications, store.notifications_dnd_while_sharing }, function(payload, sharing)
    return payload and payload.dnd and "on" or sharing ~= false and "sharing" or "off"
end, "sharing")

-- The list as it stood when the pointer or a draft took hold of it. Arrivals wait for the release,
-- counted over the list, so rows never shift while one is being read or answered.
local held_places = state("notification_history_held", {})

-- `mantle.applications` supplies desktop-file names and icons. `util.today` moves "today" at midnight.
local feed = computed({ mantle.notifications, mantle.applications, util.today, held_places },
    function(payload, applications, today, places)
        local groups, waiting = notifications.group_held(notifications.history(payload), applications, places)
        return { sections = notifications.notification_sections(groups, today), waiting = waiting }
    end, { sections = {}, waiting = {} })
local sections = feed:map(function(shown) return shown.sections end)
local waiting = feed:map(function(shown) return shown.waiting end)

ui_state.panel_showing(KIND):on_change(function(showing)
    if showing then
        ui.open_history()
    else
        ui.mark_popups_seen(waiting:get())
    end
    ui.composing:set(false)
end)

ui.held:on_change(function(held)
    held_places:set(held and notifications.places(sections:get()) or {})
end)

-- Rows cut by the list's bottom edge fade out, so the cut reads as more below. The end marker has no
-- height while it is too far down to be built.
local more_below = computed({ geometry(END), geometry(FEED) }, function(last, view)
    return last.height == 0 or last.y + last.height > view.y + view.height + 1
end)
local function edge(alpha)
    return { gradient = "linear", stops = { { 0, "#000000" }, { 0.92, "#000000" }, { 1, theme.with_opacity("#000000", alpha) } } }
end
local FADE, SOLID = edge(0), edge(1)

local empty = mantle.notifications:map(function(payload) return #notifications.history(payload) == 0 end, true)

-- "1st", "2nd", "3rd", "4th", with the teens all "th". `day` is a day of the month.
local function ordinal(day)
    if day >= 11 and day <= 13 then
        return "th"
    end
    local ones = day % 10
    return ones == 1 and "st" or ones == 2 and "nd" or ones == 3 and "rd" or "th"
end

-- The panel has room to spell out the day and month; the time is the bar's clock right above.
local function long_date(seconds)
    local day = os.date("*t", seconds).day
    return string.format("%s %d%s of %s", os.date("%A", seconds), day, ordinal(day), os.date("%B %Y", seconds))
end

local daylight = weather.sky:map(function(sky)
    local sun = sky.sun
    return sun and string.format("%s %s · in %s", sun.day and "Sunset" or "Sunrise", os.date("%I:%M %p", sun.turn),
        util.duration(sun.turn - sky.now)) or ""
end)

local SKY_COLOURS = {
    ground = theme.rgba(theme.BG),
    blue = theme.rgba(theme.BLUE),
    teal = theme.rgba(theme.TEAL),
    dusk = theme.rgba(theme.ACCENT),
    glow = theme.rgba(theme.PEACH),
    sun_color = theme.rgba(theme.YELLOW),
    night = theme.rgba(theme.CRUST),
    cloud = theme.rgba(theme.INACTIVE),
    moon = theme.rgba(theme.dark and theme.FG or theme.ACCENT),
    star = theme.rgba(theme.dark and theme.FG or theme.BG),
    line_color = theme.rgba(theme.FG),
    dark = theme.dark and 1 or 0,
}

-- Hidden with the panel, so the loop draws nothing while it is closed.
local sky = shader {
    width = "fill",
    height = "fill",
    source = mantle.config_dir .. "/shaders/sky.frag",
    animate = { progress = { duration = 40000, easing = "linear", keyframes = { 0, 1 }, loops = "infinite" } },
    params = weather.sky:map(function(now)
        ---@type table<string, number|number[]>
        local params = {
            condition = now.condition,
            has_sun = now.sun and 1 or 0,
            day = now.sun and now.sun.day and 1 or 0,
            travelled = now.sun and now.sun.travelled or 0
        }
        for name, value in pairs(SKY_COLOURS) do params[name] = value end
        return params
    end),
}

local function clear_all()
    for _, group in ipairs(sections:get()) do
        notifications.dismiss(group.items or {})
    end
end

-- Arrivals join on top. The answered message keeps its place at the head of its own group, open to
-- show what joined it right below: its field, and the text in it, live only as long as its node.
local function show_new()
    local places, draft = held_places:get(), ui.reply_active_id:get()
    local groups = notifications.group_notifications(notifications.history(mantle.notifications:get()),
        mantle.applications:get())
    for _, group in ipairs(groups) do
        if util.find(group.items, function(notification) return notification.id == draft end) then
            local kept, joined = {}, {}
            for _, notification in ipairs(group.items) do
                table.insert(places[tostring(notification.id)] and kept or joined, notification)
            end
            table.sort(kept, function(left, right)
                return places[tostring(left.id)].at < places[tostring(right.id)].at
            end)
            group.items = util.concat(util.concat({ kept[1] }, joined), { table.unpack(kept, 2) })
            if #joined > 0 then ui.expanded_groups:set(util.with(ui.expanded_groups:get(), group.key, true)) end
        end
    end
    held_places:set(notifications.places(groups))
    scroll(FEED):scroll_to(0)
end

-- Over the list, so showing up moves no row, and on the first heading, so a second click lands on
-- nothing once it is gone.
local new_pill = rect {
    align_h = "center",
    background = theme.BG,
    radius = theme.radius.md,
    visible = waiting:map(function(list) return #list > 0 end),
    opacity = 1,
    animate = { opacity = { duration = theme.animation_ms, from = 0 } },
    children = { action_button(waiting:map(function(list) return string.format("Show %d new", #list) end), show_new,
        "notification-show-new", { height = theme.control.sm, glyph = icons.chevron_up }) },
}

local clear_row = row {
    width = "fill",
    -- In line with the controls inside the cards above.
    padding = { left = theme.spacing.md + theme.border_width, right = theme.spacing.md + theme.border_width },
    align_h = "end",
    visible = empty:map(function(none) return not none end),
    children = {
        action_button("Clear all", clear_all, "notification-clear-all", { tone = "quiet" }),
    },
}

local feed_list = list {
    width = "fill",
    -- What the open forecast and system detail measure, so the panel stays on screen with both open.
    max_height = computed({ ui.forecast.expanded, geometry(ui.forecast.slot .. "-details"), ui.system.expanded,
        geometry(ui.system.slot .. "-details") }, function(forecast, forecast_box, detail, detail_box)
        return math.max(0, theme.notification_list_height - (forecast and forecast_box and forecast_box.height or 0)
            - (detail and detail_box and detail_box.height or 0))
    end),
    scroll = scroll(FEED),
    geometry = geometry(FEED),
    animate = { scroll = theme.scroll_ease },
    spacing = theme.spacing.sm,
    items = sections:map(function(rows) return util.concat(rows, #rows > 0 and { { kind = "end", key = END } } or {}) end),
    each = function(item)
        if item.kind == "header" then
            return section_header(item.label)
        elseif item.kind == "end" then
            return rect { height = theme.border_width, margin = { top = -theme.spacing.sm }, geometry = geometry(END) }
        end
        -- The history scope: lighter ground than the popup's, a timestamp, and no flight in from
        -- an edge this surface does not touch.
        return notification_card(item, ui, { scope = "history", feed = FEED })
    end,
    key = function(item)
        return item.key
    end,
}

local body = {
    -- You, the date and the light left beside the sky outside, then the reading it shows.
    column {
        width = "fill",
        radius = theme.radius.md,
        clip = "rounded",
        background = theme.GLASS_CONTENT,
        children = {
            rect { width = "fill", children = { sky, column {
                width = "fill",
                padding = theme.spacing.md,
                children = { panel_header {
                    title = identity.full_name,
                    icon = identity.initials,
                    initials = true,
                    subtitle = util.label(util.today, long_date),
                    detail = daylight,
                } },
            } } },
            rect { width = "fill", height = theme.border_width, background = theme.BORDER_SUBTLE },
            column { width = "fill", padding = theme.spacing.xs, children = { weather_widget } },
        },
    },
    column {
        width = "fill",
        spacing = theme.spacing.xs,
        children = {
            section_header("Do not disturb"),
            segmented {
                slot = "notifications-dnd",
                tone = "subtle",
                options = { "off", "sharing", "on" },
                value = dnd_mode,
                format = function(mode) return DND_LABELS[mode] end,
                on_select = function(mode)
                    mantle.notifications:set_dnd(mode == "on")
                    -- "On" keeps the sharing rule for when it is turned off again.
                    if mode ~= "on" then
                        store:set("notifications_dnd_while_sharing", mode == "sharing")
                    end
                end,
            },
        },
    },
    system_info,
    column {
        width = "fill",
        spacing = theme.spacing.md,
        -- Same hold as the popup. The regions are separate because the two surfaces never overlap.
        hover = hover("notification_history_region"),
        on_hover = function(hovered)
            ui.reading:set(hovered)
        end,
        children = {
            rect { width = "fill", children = {
                column {
                    width = "fill",
                    mask = more_below:map(function(more) return more and FADE or SOLID end),
                    children = { feed_list },
                },
                new_pill,
            } },
            panel_empty_state(
                "All caught up",
                -- Only once the last card's fade has played: a leaving card keeps its room, so the state
                -- arriving beside it grew the card down before it shrank. `delay` reads non-boolean before its
                -- first change, which counts as settled.
                computed({ empty, delay(empty, theme.animation_ms) }, function(now, was)
                    return now == true and was ~= false
                end)
            ),
            clear_row,
        },
    },
}

return {
    kind = KIND,
    width = theme.notification_panel_width,
    keyboard = "on_demand",
    body = body,
}

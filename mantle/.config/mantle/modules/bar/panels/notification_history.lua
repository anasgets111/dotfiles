-- The clock's panel: you and the date under the sky outside with the weather at its foot, do not
-- disturb, system, then the sectioned history feed and its Clear all.
local theme = require("config.theme")
local util = require("lib.util")
local notifications = require("lib.notifications")
local ui = require("lib.notification_state")
local store = require("lib.store")
local section_header = require("components.section_header")
local panel_header = require("components.panel_header")
local panel_empty_state = require("components.panel_empty_state")
local segmented = require("components.segmented")
local action_button = require("components.action_button")
local notification_card = require("components.notification_card")
local disclosure = require("lib.disclosure")
local weather = require("lib.weather")
local identity = require("lib.identity")
local system_info = require("modules.bar.indicators.system_info")
local weather_widget = require("modules.bar.indicators.weather")
local ui_state = require("lib.ui_state")

local KIND = "notifications"

ui_state.panel_showing(KIND):on_change(function(showing)
    if showing then
        ui.open_history()
    else
        ui.mark_popups_seen()
    end
end)

local function feed(payload)
    return (payload and payload.feed) or {}
end

-- One radio over two settings: DND itself, and the rule that mutes popups while the screen is shared.
local DND_LABELS = { off = "Off", sharing = "While sharing", on = "On" }
local dnd_mode = computed({ mantle.notifications, store.notifications_dnd_while_sharing }, function(payload, sharing)
    return payload and payload.dnd and "on" or sharing ~= false and "sharing" or "off"
end, "sharing")

-- `mantle.applications` supplies desktop-file names and icons. `util.today` moves "today" at midnight.
local sections = computed({ mantle.notifications, mantle.applications, util.today },
    function(payload, applications, today)
        local groups = notifications.group_notifications(feed(payload), applications, { history = true })
        return notifications.notification_sections(groups, today)
    end, {})

-- What the feed lists, so Clear all names and removes exactly that.
local function history(payload)
    return util.filter(feed(payload), notifications.kept_in_history)
end
local history_count = mantle.notifications:map(function(payload) return #history(payload) end, 0)
local empty = history_count:map(function(count) return count == 0 end)
local clear_asked = disclosure.state("notifications_clear_asked", false)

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
    clear_asked:set(false)
    for _, notification in ipairs(history(mantle.notifications:get())) do
        mantle.notifications:dismiss(notification.id)
    end
end

local ask_button = { action_button("Clear all", function() clear_asked:set(true) end, "notification-clear-all",
    { tone = "quiet" }) }
local confirm_buttons = {
    action_button("Cancel", function() clear_asked:set(false) end, "notification-clear-cancel", { tone = "quiet" }),
    action_button(history_count:map(function(count) return string.format("Clear %d", count) end), clear_all,
        "notification-clear-confirm"),
}

local clear_row = row {
    width = "fill",
    align_h = "end",
    spacing = theme.spacing.sm,
    visible = empty:map(function(none) return not none end),
    -- Dismissing is final, so the count is confirmed first.
    children = clear_asked:map(function(asked) return asked and confirm_buttons or ask_button end),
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
    list {
        width = "fill",
        -- What the open forecast and system detail measure, so the panel stays on screen with both open.
        max_height = computed({ state("weather_expanded_notifications", false),
            geometry("weather-toggle-notifications-details"), state("sysinfo_expanded_notifications", false),
            geometry("sysinfo-notifications-details") }, function(forecast, forecast_box, detail, detail_box)
            return theme.notification_list_height - (forecast and forecast_box and forecast_box.height or 0)
                - (detail and detail_box and detail_box.height or 0)
        end),
        scroll = scroll("notification_feed"),
        animate = { scroll = theme.scroll_ease },
        spacing = theme.spacing.sm,
        -- Same hold as the popup: expiry must not reorder the list under a pointer. The regions are
        -- separate because the two surfaces never overlap.
        hover = hover("notification_history_region"),
        on_hover = function(hovered)
            mantle.notifications:hold_expiry(hovered and 300 or 0)
        end,
        items = sections,
        each = function(item)
            if item.kind == "header" then
                return section_header(item.label)
            end
            -- The history scope: lighter ground than the popup's, a timestamp, and no flight in from
            -- an edge this surface does not touch.
            return notification_card(item, ui, { scope = "history" })
        end,
        key = function(item)
            return item.key
        end,
    },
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
}

return {
    kind = KIND,
    width = theme.notification_panel_width,
    keyboard = "on_demand",
    body = body,
}

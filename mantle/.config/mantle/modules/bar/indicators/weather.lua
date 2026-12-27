-- The clock panel's weather row, opening on ten days of temperature ranges. Like
-- `indicators/system_info.lua` it lives under `indicators/` but only `panels/notification_history.lua` uses it.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local weather = require("lib.weather")
local notification_state = require("lib.notification_state")
local cell = require("components.cell")
local glyph = require("components.glyph")
local panel_row = require("components.panel_row")
local panel_action_icon = require("components.panel_action_icon")

local BAR = theme.spacing.xs + 1
local DOT = BAR * 2

-- Half-up rounding, not `%.0f`'s half-to-even.
local function degrees(value)
    return string.format("%d°", math.floor((value or 0) + 0.5))
end

-- By date, since a forecast stored before midnight still leads with the day before yesterday.
local function today_index(daily, now)
    local today = os.date("%Y-%m-%d", now)
    for index, date in ipairs(daily.time or {}) do
        if date == today then
            return index
        end
    end
end

-- Cold to warm across the shown days' own extremes, so a colour means the same degree on every bar.
local function heat(t)
    return t < 0.5 and theme.mix(theme.BLUE, theme.ACCENT, t * 2) or theme.mix(theme.ACCENT, theme.PEACH, t * 2 - 1)
end

local function range_row(daily, index, today, low, span, now)
    local min, max = daily.temperature_2m_min[index] or 0, daily.temperature_2m_max[index] or 0
    local from, to = (min - low) / span, (max - low) / span
    local track = row {
        width = "fill",
        height = BAR,
        align_v = "center",
        radius = BAR / 2,
        background = theme.SURFACE,
        children = {
            rect { width = util.percent(from) },
            rect {
                width = util.percent(to - from),
                height = "fill",
                radius = BAR / 2,
                background = { gradient = "linear", angle = 90,
                    stops = { { 0, heat(from) }, { 0.5, heat((from + to) / 2) }, { 1, heat(to) } } },
            },
        },
    }
    local bar = track
    if today then
        -- Now, on the same scale, as a dot ringed in the panel's ground.
        bar = rect {
            width = "fill",
            height = DOT,
            align_v = "center",
            children = { track, row {
                width = "fill",
                height = DOT,
                children = {
                    rect { width = util.percent((now - low) / span) },
                    rect {
                        width = DOT,
                        height = DOT,
                        radius = DOT / 2,
                        translate = { x = -DOT / 2 },
                        background = theme.FG,
                        border_width = theme.border_width_medium,
                        border_color = theme.BG,
                    },
                },
            } },
        }
    end
    local code = math.floor((daily.weathercode or {})[index] or -1)
    return row {
        width = "fill",
        height = theme.control.xs,
        align_v = "center",
        spacing = theme.spacing.sm,
        children = {
            cell(today and util.bold("Today") or weather.weekday(daily.time[index]), today and theme.ACCENT or theme.DIM,
                theme.font.sm, { width = theme.weather_day_width, align_v = "center" }),
            glyph(weather.glyph(code), today and theme.ACCENT or theme.FG, theme.icon.sm, { align_v = "center" }),
            cell(degrees(min), theme.DIM, theme.font.sm, { width = theme.weather_degree_width, align = "end", align_v = "center" }),
            bar,
            cell(util.bold(degrees(max)), theme.FG, theme.font.sm,
                { width = theme.weather_degree_width, align = "end", align_v = "center" }),
        },
    }
end

local days = computed({ weather.daily, weather.temperature, util.today }, function(daily, now, noon)
    local first = today_index(daily, noon)
    if not first then
        return {}
    end
    local last, low, high = math.min(#daily.time, first + 9), math.huge, -math.huge
    for index = first, last do
        low = math.min(low, daily.temperature_2m_min[index] or low)
        high = math.max(high, daily.temperature_2m_max[index] or high)
    end
    local rows = {}
    for index = first, last do
        rows[#rows + 1] = range_row(daily, index, index == first, low, math.max(1, high - low), now)
    end
    return rows
end, {})

return panel_row {
    slot = notification_state.forecast.slot,
    icon = weather.code:map(weather.glyph),
    title = "Weather",
    -- The reading, today's range and its age; without a forecast, why, with the refresh as the retry.
    subtitle = computed({ weather.failed, weather.code, weather.temperature, weather.daily, weather.updated_at,
        mantle.clock }, function(bad, code, now, daily, at, system)
        local ago = weather.time_ago(at, system.time)
        local today = today_index(daily, system.time)
        if not today then
            return bad and "Weather unavailable" or "Loading forecast…"
        elseif bad then
            return "Couldn't update · last reading " .. ago
        end
        return string.format("%s %s · H %s L %s · updated %s", degrees(now), weather.info(code).desc,
            degrees(daily.temperature_2m_max[today]), degrees(daily.temperature_2m_min[today]), ago)
    end, "Loading forecast…"),
    expanded = notification_state.forecast.expanded,
    animate_details = true,
    trailing = panel_action_icon(icons.refresh, weather.refresh, {
        slot = "weather-refresh-notifications",
        spinning = weather.fetching,
    }),
    details = column {
        width = "fill",
        padding = { left = theme.icon.md + theme.spacing.sm },
        children = days,
    },
}

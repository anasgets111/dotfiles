-- One control holds the notification state and clock. Date and time share one cell, since two read
-- as two modules, and seconds are omitted: a per-second clock re-resolves for a digit nobody reads.
-- Twelve-hour with AM/PM is fixed, because a config has no locale to ask.
local theme = require("config.theme")
local util = require("lib.util")
local cell = require("components.cell")
local glyph = require("components.glyph")
local tooltip = require("components.tooltip")
local calendar = require("modules.bar.panels.minimal_calendar")
local weather = require("lib.weather")

local icons = require("config.icons")
local ui_state = require("lib.ui_state")
local notifications = require("lib.notifications")
local notification_history = require("modules.bar.panels.notification_history")
local icon_button = require("components.icon_button")
local swap = require("components.swap")

local SLOT = "clock"

-- Time is the bar's one always-on readout, so it alone is bold; the date steps back and the weather,
-- once there is a reading (`weather.code` holds `-1` until then), leads as a tinted glyph.
local INK = theme.text_contrast(theme.GLASS_CONTROL)
local TINT = { weather_sunny = theme.YELLOW, weather_rain = theme.BLUE, weather_storm = theme.PEACH }
local has_weather = weather.code:map(function(code) return code >= 0 end)
local weather_glyph = glyph(weather.code:map(weather.glyph), weather.code:map(function(code)
    return TINT[weather.info(code).glyph] or theme.DIM
end), theme.icon.md, {
    align_v = "center",
    font_variations = theme.symbol_axes.filled,
    visible = has_weather,
})
local temperature = cell(weather.temperature:map(function(celsius)
    return string.format("%d°", celsius)
end), INK, theme.font.sm, { align_v = "center", visible = has_weather })
local date = cell(util.label(util.today, function(noon)
    return os.date("%a %d %b", noon)
end), INK, theme.font.sm, { align_v = "center" })
local time = cell(util.label(util.minute, function(minute)
    return {
        { text = os.date("%I:%M", minute * 60), bold = true },
        { text = os.date(" %p", minute * 60) },
    }
end), INK, theme.font.sm, { align_v = "center" })

-- The only tooltip with an explicit `width`/`height`: its `width = "fill"` rows and fixed-cell grid
-- leave `components/tooltip.lua` no content-sized extent to measure, and a month is four to six
-- weeks tall.
local DATE_LINE = math.ceil(theme.font.sm * 1.2)
local TIME_LINE = math.ceil(theme.font.xs * 1.2)

local clock_tooltip = tooltip({
    slot = SLOT,
    width = calendar.width + theme.spacing.sm * 2,
    -- The date line carries no air of its own, and shared `xs` left it against the border.
    padding_v = theme.spacing.md,
    height = calendar.height:map(function(grid)
        -- Date, time and the two weather lines, each `sm` over `xs`, then the two `xs` action lines, each
        -- followed by a gap.
        return grid + (DATE_LINE + TIME_LINE) * 2 + TIME_LINE * 2 + theme.spacing.md * 2 + theme.spacing.xs * 6
    end),
    children = {
        -- Two runs in one cell, not a row: this tip declares its width, and "Thunderstorm: Slight
        -- or moderate in Giza, Egypt" is half again wider than a month grid, so it must elide.
        cell(computed({ weather.code, weather.location }, function(code, where)
            if code < 0 then
                return ""
            end
            local place = where.place_name or ""
            return {
                { text = weather.info(code).desc },
                { text = place ~= "" and (" in " .. place) or "", color = theme.DIM },
            }
        end), theme.TOOLTIP_FG, theme.font.sm, { width = "fill", align = "center" }),
        cell(computed({ weather.updated_at, mantle.clock }, function(at, system)
            local ago = system and system.time and weather.time_ago(at, system.time) or ""
            return ago ~= "" and ("Last updated " .. ago) or ""
        end, ""), theme.DIM, theme.font.xs, { width = "fill", align = "center" }),
        cell(util.label(mantle.clock, function(system)
            return os.date("%A %d %B %Y", system.time)
        end), theme.TOOLTIP_FG, theme.font.sm, { width = "fill", align = "center" }),
        cell(util.label(mantle.clock, function(system)
            return os.date("%I:%M:%S %p", system.time)
        end), theme.DIM, theme.font.xs, { width = "fill", align = "center" }),
        calendar.node,
        cell("Click for notifications", theme.DIM, theme.font.xs, { width = "fill", align = "center" }),
        cell("Middle-click for Do Not Disturb", theme.DIM, theme.font.xs, { width = "fill", align = "center" }),
    },
})

-- What the panel would list, so the count never names entries the panel does not show.
local function waiting(payload)
    local count = 0
    for _, notification in ipairs((payload and payload.feed) or {}) do
        if notifications.kept_in_history(notification) then
            count = count + 1
        end
    end
    return count
end

-- Do-not-disturb wins over the waiting count.
local QUIET = { glyph = icons.bell, colour = INK, axes = theme.symbol_axes.outline, count = 0 }
local inbox = mantle.notifications:map(function(payload)
    if payload and payload.dnd then
        return { glyph = icons.bell_off, colour = theme.DIM, axes = theme.symbol_axes.outline, count = 0 }
    end
    local count = waiting(payload)
    return count > 0
        and { glyph = icons.bell_active, colour = theme.ACCENT, axes = theme.symbol_axes.filled, count = count }
        or QUIET
end, QUIET)
local bell = row {
    align_v = "center",
    spacing = theme.spacing.xs / 2,
    children = {
        swap(inbox:map(function(look) return look.glyph end), function(shown)
            return glyph(shown, inbox:map(function(look) return look.colour end), theme.icon.md, {
                align_v = "center",
                font_variations = inbox:map(function(look) return look.axes end),
            })
        end, { align_v = "center" }),
        cell(util.bold(inbox:map(function(look) return tostring(look.count) end)), theme.ACCENT, theme.font.sm, {
            align_v = "center",
            visible = inbox:map(function(look) return look.count > 0 end),
        }),
    },
}

local function open(rect)
    ui_state.toggle_panel(notification_history.kind, rect)
end

-- Bell and clock share one click target; calendar detail stays in the clock tooltip.
local clock_pill = icon_button(nil, nil, {
    slot = SLOT,
    accessible_name = "Clock and notifications",
    radius = theme.item_radius,
    selected = ui_state.panel_showing(notification_history.kind),
    on_buttons = {
        left = open,
        right = open,
        middle = function()
            local inbox = mantle.notifications:get()
            mantle.notifications:set_dnd(not (inbox and inbox.dnd))
        end,
    },
    content = row {
        height = "fill",
        align_v = "center",
        spacing = theme.spacing.sm,
        -- Without this inset, bell and minutes run under the pill's radius.
        padding = { left = theme.spacing.sm, right = theme.spacing.md },
        children = {
            bell,
            row { align_v = "center", spacing = theme.spacing.xs, children = { weather_glyph, temperature } },
            rect { width = theme.border_width, height = theme.icon.md, align_v = "center", background = theme.GLASS_BORDER },
            date,
            time,
        },
    },
})


return { indicator = clock_pill, tooltips = { clock_tooltip } }

-- One button holds the bell, the weather and the clock. Seconds are omitted: a per-second clock re-resolves
-- for a digit nobody reads. Twelve-hour is fixed, because a config has no locale to ask.
local theme = require("config.theme")
local util = require("lib.util")
local icons = require("config.icons")
local cell = require("components.cell")
local glyph = require("components.glyph")
local swap = require("components.swap")
local tooltip = require("components.tooltip")
local button = require("modules.bar.button")
local calendar = require("modules.bar.panels.minimal_calendar")
local weather = require("lib.weather")
local ui_state = require("lib.ui_state")
local notification_state = require("lib.notification_state")
local notification_history = require("modules.bar.panels.notification_history")

local SLOT = "clock"

local function words(content, opts)
    return cell(content, theme.FG, theme.font.sm, util.with(opts, "align_v", "center"))
end

-- `weather.code` holds -1 until there is a reading.
local TINT = { weather_sunny = theme.YELLOW, weather_rain = theme.BLUE, weather_storm = theme.PEACH }
local weather_now = row {
    align_v = "center",
    spacing = theme.spacing.xs,
    visible = weather.code:map(function(code) return code >= 0 end),
    children = {
        glyph(computed({ weather.code, weather.night }, weather.glyph), weather.code:map(function(code)
            return TINT[weather.info(code).glyph] or theme.DIM
        end), theme.icon.md, { align_v = "center", font_variations = theme.symbol_axes.filled }),
        words(weather.temperature:map(function(celsius) return string.format("%d°", celsius) end)),
    },
}

-- Pop-ups held back, by Do Not Disturb or a shared screen, win over the waiting count.
local inbox = computed({ mantle.notifications, notification_state.count, notification_state.sharing },
    function(payload, waiting, sharing)
        local muted = payload.dnd or sharing
        local count = muted and 0 or waiting
        return {
            glyph = muted and icons.bell_off or count > 0 and icons.bell_active or icons.bell,
            count = count,
        }
    end, { glyph = icons.bell, count = 0 })
local bell = row {
    align_v = "center",
    spacing = theme.spacing.xs,
    children = {
        swap(inbox:map(function(look) return look.glyph end), function(shown)
            return glyph(shown, theme.FG, theme.icon.md, {
                font_variations = shown == icons.bell_active and theme.symbol_axes.filled or theme.symbol_axes.outline,
            })
        end, { align_v = "center" }),
        words(inbox:map(function(look) return tostring(look.count) end), {
            bold = true, visible = inbox:map(function(look) return look.count > 0 end),
        }),
    },
}

local date_and_time = words(util.label(util.minute, function(minute)
    local at = minute * 60
    return {
        { text = os.date("%a %d %b ", at):gsub(" 0", " ") },
        { text = (os.date("%I:%M", at):gsub("^0", "")),   bold = true },
        { text = os.date(" %p", at) },
    }
end))

local open = ui_state.panel_toggler(notification_history.kind)

return {
    indicator = button.new {
        slot = SLOT,
        name = "Clock and notifications",
        content = { row {
            align_v = "center",
            spacing = theme.spacing.sm,
            padding = { left = theme.spacing.xs, right = theme.spacing.xs },
            children = { bell, weather_now, date_and_time },
        } },
        on = {
            left = open,
            right = open,
            middle = function()
                local payload = mantle.notifications:get()
                mantle.notifications:set_dnd(not (payload and payload.dnd))
            end,
        },
        open = ui_state.panel_showing(notification_history.kind),
    },
    tooltips = { tooltip {
        slot = SLOT,
        width = calendar.width + theme.spacing.md * 2,
        children = {
            cell(util.label(util.today, function(noon) return (os.date("%A %d %B", noon):gsub(" 0", " ")) end), theme.FG,
                theme.font.sm, { width = "fill", bold = true }),
            -- Short, so all but a long city fits one line.
            cell(computed({ weather.code, weather.location, weather.updated_at, mantle.clock },
                function(code, where, at, system)
                    local place = (where.place_name or ""):match("^[^,]*")
                    return code < 0 and "" or weather.info(code).desc .. (place ~= "" and " in " .. place or "")
                        .. (at > 0 and ", " .. util.ago(at, system.time) or "")
                end, ""), theme.DIM, theme.font.xs, {
                width = "fill", wrap = "word", max_lines = 2, visible = weather.code:map(function(code) return code >= 0 end),
            }),
            column {
                width = "fill",
                padding = { top = theme.spacing.sm, bottom = theme.spacing.sm },
                children = { calendar.node },
            },
            cell("Middle-click for Do Not Disturb", theme.DIM, theme.font.xs, { width = "fill" }),
        },
    } },
}

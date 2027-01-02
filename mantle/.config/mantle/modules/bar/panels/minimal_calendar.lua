-- A month as a grid with today marked: `os.date`/`os.time` arithmetic with `mantle.clock.time`
-- supplying *today*, so it needs no calendar capability and none should be added.
local theme = require("config.theme")
local util = require("lib.util")
local icons = require("config.icons")
local ui = require("lib.notification_state")
local cell = require("components.cell")
local action_button = require("components.action_button")
local panel_action_icon = require("components.panel_action_icon")
local clock_header = require("modules.bar.panels.clock_header")

local COLUMNS, WEEKS = 7, 6
local DAY_NAMES = { "Su", "Mo", "Tu", "We", "Th", "Fr", "Sa" }

-- The month `offset` from today's, as noons, so a time change never moves a date. Lua's normalizing
-- `os.time` turns day 0 and month 13 into real ones.
local function noon_of(now, offset, day)
    local today = os.date("*t", now)
    return os.time({ year = today.year, month = today.month + offset, day = day, hour = 12 })
end

local SIDE, NAMES = theme.control.md, theme.control.xs
-- The neighbours' days too, in six weeks whatever the month, so nothing moves from one to the next.
local function weeks(now, offset)
    local lead = os.date("*t", noon_of(now, offset, 1)).wday - 1
    local month, today = os.date("%m", noon_of(now, offset, 1)), os.date("%x", now)
    local rows = {}
    for week = 0, WEEKS - 1 do
        local days = {}
        for column = 1, COLUMNS do
            local noon = noon_of(now, offset, week * COLUMNS + column - lead)
            local own = os.date("%m", noon) == month
            local is_today = own and os.date("%x", noon) == today
            days[column] = rect {
                width = "fill",
                height = SIDE,
                children = { rect {
                    width = SIDE,
                    height = SIDE,
                    align_h = "center",
                    radius = SIDE / 2,
                    background = is_today and theme.ACCENT or nil,
                    children = { cell(tostring(os.date("*t", noon).day),
                        is_today and theme.text_contrast(theme.ACCENT, theme.BG, theme.FG) or own and theme.FG
                        or theme.with_opacity(theme.DIM, 0.45),
                        theme.font.sm, { bold = is_today, width = "fill", align = "center", align_v = "center" }) },
                } },
            }
        end
        rows[week + 1] = row { width = "fill", homogeneous = true, children = days }
    end
    return rows
end

local names = row {
    width = "fill",
    height = NAMES,
    homogeneous = true,
    children = util.map(DAY_NAMES, function(name)
        return cell(name, theme.DIM, theme.font.xs, { width = "fill", align = "center", align_v = "center" })
    end),
}

local function title(now, offset) return os.date("%B %Y", noon_of(now, offset, 1)) end

local function turn(by)
    return function()
        ui.month:set(by == 0 and 0 or ui.month:get() + by)
    end
end

local GAP = (theme.clock_view_height - theme.control.md - theme.spacing.sm - NAMES - WEEKS * SIDE) // WEEKS
return column {
    width = "fill",
    children = {
        clock_header("month", computed({ util.today, ui.month }, title), {
            action_button("Today", turn(0), "calendar-today", {
                visible = ui.month:map(function(offset) return offset ~= 0 end),
            }),
            panel_action_icon(icons.chevron_left, turn(-1), { slot = "calendar-previous" }),
            panel_action_icon(icons.chevron_right, turn(1), { slot = "calendar-next" }),
        }),
        names,
        column {
            width = "fill",
            spacing = GAP,
            margin = { top = GAP },
            children = computed({ util.today, ui.month }, weeks),
        },
    },
}

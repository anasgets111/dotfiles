-- A month as a grid with today marked: `os.date`/`os.time` arithmetic with `mantle.clock.time`
-- supplying *today*, so it needs no calendar capability and none should be added.
-- `view` is the clock panel's, which turns to other months; `node`, `width` wide, is the bar clock's tooltip.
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

-- `faded` draws the neighbours' days too, in six weeks whatever the month, so nothing moves from one to the
-- next. The tooltip leaves them out.
local function weeks(now, offset, side, spacing, faded)
    local lead = os.date("*t", noon_of(now, offset, 1)).wday - 1
    local month, today = os.date("%m", noon_of(now, offset, 1)), os.date("%x", now)
    local rows = {}
    for week = 0, WEEKS - 1 do
        if not faded and week > 0 and os.date("%m", noon_of(now, offset, week * COLUMNS + 1 - lead)) ~= month then break end
        local days = {}
        for column = 1, COLUMNS do
            local noon = noon_of(now, offset, week * COLUMNS + column - lead)
            local own = os.date("%m", noon) == month
            local is_today = own and os.date("%x", noon) == today
            days[column] = rect {
                width = "fill",
                height = side,
                children = { rect {
                    width = side,
                    height = side,
                    align_h = "center",
                    radius = side / 2,
                    background = is_today and theme.ACCENT or nil,
                    children = { (own or faded) and cell(tostring(os.date("*t", noon).day),
                        is_today and theme.text_contrast(theme.ACCENT, theme.BG, theme.FG) or own and theme.FG
                        or theme.with_opacity(theme.DIM, 0.45),
                        theme.font.sm, { bold = is_today, width = "fill", align = "center", align_v = "center" }) or nil },
                } },
            }
        end
        rows[week + 1] = row { width = "fill", homogeneous = true, spacing = spacing, children = days }
    end
    return rows
end

local function names(height, spacing)
    return row {
        width = "fill",
        height = height,
        homogeneous = true,
        spacing = spacing,
        children = util.map(DAY_NAMES, function(name)
            return cell(name, theme.DIM, theme.font.xs, { width = "fill", align = "center", align_v = "center" })
        end),
    }
end

local function title(now, offset) return os.date("%B %Y", noon_of(now, offset, 1)) end

local function turn(by)
    return function()
        -- Kept open, or a first message would take the month away.
        ui.view:set("month")
        ui.month:set(by == 0 and 0 or ui.month:get() + by)
    end
end

local SIDE, NAMES = theme.control.md, theme.control.xs
local GAP = (theme.clock_view_height - theme.control.md - theme.spacing.sm - NAMES - WEEKS * SIDE) // WEEKS
local view = column {
    width = "fill",
    children = {
        clock_header("month", computed({ util.today, ui.month }, title), {
            action_button("Today", turn(0), "calendar-today", {
                visible = ui.month:map(function(offset) return offset ~= 0 end),
            }),
            panel_action_icon(icons.chevron_left, turn(-1), { slot = "calendar-previous" }),
            panel_action_icon(icons.chevron_right, turn(1), { slot = "calendar-next" }),
        }),
        names(NAMES),
        column {
            width = "fill",
            spacing = GAP,
            margin = { top = GAP },
            children = computed({ util.today, ui.month }, function(now, offset) return weeks(now, offset, SIDE, 0, true) end),
        },
    },
}

local SMALL, SPACING = theme.calendar_day, theme.spacing.xs
return {
    view = view,
    width = COLUMNS * SMALL + (COLUMNS - 1) * SPACING,
    node = column {
        width = "fill",
        spacing = SPACING,
        children = {
            cell(util.today:map(function(now) return title(now, 0) end), theme.FG, theme.font.sm,
                { bold = true, width = "fill", align = "center" }),
            names(theme.section_header_height, SPACING),
            column {
                width = "fill",
                spacing = SPACING,
                children = util.today:map(function(now) return weeks(now, 0, SMALL, SPACING, false) end),
            },
        },
    },
}

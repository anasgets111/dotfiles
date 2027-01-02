-- The top of the clock panel: the machine now, beside the weather now and the month, each a button for its view.
local theme = require("config.theme")
local util = require("lib.util")
local icons = require("config.icons")
local weather = require("lib.weather")
local cell = require("components.cell")
local glyph = require("components.glyph")
local meter = require("components.meter")
local tab = require("modules.bar.panels.clock_tab")
local glance = require("modules.bar.panels.system_info").glance
local weather_ink = require("modules.bar.panels.weather").ink

local known = weather.status:map(function(status) return status == "ok" or status == "old" end)

local HALF = (theme.clock_tab_height - theme.spacing.sm) // 2

local machine = tab("system", "System", { height = HALF * 2 + theme.spacing.sm }, function(ink)
    return { column { width = "fill", align_v = "center", spacing = theme.border_width_medium, children = util.map(glance,
        function(reading)
            -- An alarm keeps its colour while the view is open.
            local function tint(calm)
                return computed({ reading.tint, calm }, function(own, rest) return own or rest end)
            end
            return row { width = "fill", spacing = theme.spacing.sm, children = {
                cell(reading.name, tint(ink(theme.DIM)), theme.font.sm, { width = theme.clock_name_width }),
                meter(reading.level, tint(theme.FG)),
                cell(reading.value, tint(ink(theme.FG)), theme.font.sm,
                    { bold = true, width = theme.system_percent_width, align = "end" }),
            } }
        end) } }
end)

local sky = tab("weather", "Weather", { height = HALF }, function(ink)
    return {
        glyph(computed({ known, weather.code, weather.night }, function(on, code, dark)
            return on and weather.glyph(code, dark) or icons.weather_cloud
        end), ink(computed({ known, weather.code }, function(on, code)
            return on and weather_ink(code) or theme.DIM
        end)), theme.icon.lg, { align_v = "center", font_variations = theme.symbol_axes.filled }),
        cell(computed({ known, weather.temperature }, function(on, celsius)
            return on and string.format("%d°", celsius) or "Weather"
        end), ink(theme.FG), util.choose(known, theme.font.md, theme.font.sm), { bold = true, align_v = "center" }),
        cell(weather.location:map(function(where) return (where.place_name or ""):match("^[^,]*") end), ink(theme.DIM),
            theme.font.xs, { visible = known, max_width = theme.clock_side_width // 4, align_v = "center" }),
        cell(computed({ weather.status, weather.range }, function(status, range)
            return status == "loading" and "Updating" or status == "none" and "Unavailable" or range
        end), ink(theme.DIM), theme.font.sm, { width = "fill", align = "end", align_v = "center" }),
    }
end)

-- The bar has the date.
local month = tab("month", "Calendar", { height = HALF }, function(ink)
    return {
        glyph(icons.calendar, ink(theme.DIM), theme.icon.lg, { align_v = "center" }),
        cell(util.label(util.today, function(noon) return os.date("%B", noon) end), ink(theme.FG), theme.font.sm,
            { bold = true, align_v = "center" }),
        cell(util.label(util.today, function(noon) return "Week " .. tonumber(os.date("%V", noon)) end), ink(theme.DIM),
            theme.font.sm, { width = "fill", align = "end", align_v = "center" }),
    }
end)

return row {
    width = "fill",
    spacing = theme.spacing.sm,
    children = { machine, column { width = theme.clock_side_width, spacing = theme.spacing.sm, children = { sky, month } } },
}

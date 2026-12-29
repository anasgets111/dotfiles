-- The top of the clock panel: today and the weather now, each a button for its view.
local theme = require("config.theme")
local util = require("lib.util")
local icons = require("config.icons")
local weather = require("lib.weather")
local ui = require("lib.notification_state")
local cell = require("components.cell")
local glyph = require("components.glyph")
local weather_ink = require("modules.bar.panels.weather").ink

-- `ink` answers with the accent while the view is open, else with the colour given.
local function tab(view, name, margin, children)
    local open = util.is(ui.shown_view, view)
    local hovered = hover("clock-tab-" .. view)
    local function ink(colour)
        return computed({ open, colour }, function(on, own) return on and theme.ACCENT or own end)
    end
    return row {
        height = theme.clock_tab_height,
        -- The ground reaches past the words, which stay on the panel's edge.
        margin = margin,
        padding = { left = theme.spacing.md, right = theme.spacing.md },
        spacing = theme.spacing.md,
        radius = theme.radius.md,
        accessible_name = name,
        hover = hovered,
        background = computed({ open, hovered }, function(on, hot)
            return on and theme.ACCENT_LIGHT or hot and theme.FILL_HOVER or theme.FILL
        end),
        animate = { background = theme.motion.hover },
        on_click = util.on_left(function() ui.toggle_view(view) end),
        children = children(ink),
    }
end

local known = weather.status:map(function(status) return status == "ok" or status == "old" end)

return row {
    width = "fill",
    margin = { top = -theme.spacing.sm },
    children = {
        tab("month", "Calendar", { left = -theme.spacing.md }, function(ink)
            return {
                cell(util.label(util.today, function(noon) return tostring(os.date("*t", noon).day) end), ink(theme.FG),
                    theme.font.xxl, { bold = true, align_v = "center" }),
                column { align_v = "center", children = {
                    cell(util.label(util.today, function(noon) return os.date("%A", noon) end), ink(theme.FG), theme.font.md,
                        { bold = true }),
                    cell(util.label(util.today, function(noon) return "Week " .. tonumber(os.date("%V", noon)) end),
                        ink(theme.DIM), theme.font.sm),
                } },
            }
        end),
        rect { width = "fill" },
        tab("weather", "Weather", { right = -theme.spacing.md }, function(ink)
            local night = computed({ weather.daily, util.minute }, function(daily, minute)
                return weather.night(daily, minute * 60)
            end)
            return {
                glyph(computed({ known, weather.code, night }, function(on, code, dark)
                    return on and weather.glyph(code, dark) or icons.weather_cloud
                end), ink(computed({ known, weather.code }, function(on, code)
                    return on and weather_ink(code) or theme.DIM
                end)), theme.icon.xl, { align_v = "center", font_variations = theme.symbol_axes.filled }),
                column { align_v = "center", children = {
                    cell(computed({ known, weather.temperature }, function(on, celsius)
                        return on and string.format("%d°", celsius) or "Weather"
                    end), ink(theme.FG), util.choose(known, theme.font.lg, theme.font.md), { bold = true, line_height = 1.1 }),
                    cell(computed({ weather.status, weather.code }, function(status, code)
                        return status == "loading" and "Updating" or status == "none" and "Not available"
                            or weather.info(code).desc
                    end), ink(theme.DIM), theme.font.sm),
                } },
            }
        end),
    },
}

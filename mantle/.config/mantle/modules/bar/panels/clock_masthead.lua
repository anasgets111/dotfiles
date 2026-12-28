-- The top card of the clock panel: you, the date and the light left beside the sky outside, then the
-- weather it shows.
local theme = require("config.theme")
local util = require("lib.util")
local weather = require("lib.weather")
local identity = require("lib.identity")
local panel_header = require("components.panel_header")
local weather_widget = require("modules.bar.panels.weather")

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

return column {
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
}

-- Cava's spectrum across the middle of the bar, behind the title, as waves or bars. It fades out towards its ends
-- and the bar's lower edge, and is gone while nothing sounds.
local theme = require("config.theme")
local cava = require("lib.cava")
local store = require("lib.store")

local SPECTRUM = {}
for index, color in ipairs(theme.SPECTRUM) do
    for channel, value in ipairs(theme.rgba(color)) do
        SPECTRUM[(index - 1) * 4 + channel] = value
    end
end

return rect {
    width = "fill",
    height = "fill",
    -- Silence carries no frame count.
    opacity = cava.levels:map(function(levels) return levels.frame and 1 or 0 end),
    animate = { opacity = theme.animation_ms },
    children = { shader {
        width = "fill",
        height = "fill",
        source = store.media_visualizer:map(function(kind)
            return mantle.config_dir .. (kind == "bars" and "/shaders/cava_bars.frag" or "/shaders/cava_wave.frag")
        end),
        params = cava.levels:map(function(levels)
            return {
                levels = levels,
                -- Bars.
                count = cava.BARS,
                gap = theme.border_width,
                min_height = theme.border_width_medium,
                color = theme.rgba(theme.ACCENT_MEDIUM),
                -- Waves.
                phase = levels.frame or 0,
                -- A backdrop to the title, never brighter than it.
                strength = theme.opacity.medium,
                stops = SPECTRUM,
            }
        end),
    } },
}

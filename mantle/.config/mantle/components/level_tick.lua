-- A 2 px mark across a level's track, such as 100% on a volume that goes past it. It reads on the fill and off it.
local theme = require("config.theme")
local util = require("lib.util")

---@param at number|Bound Its place, 0 to 1 of the track; `nil` or `false` hides it.
---@param covered Signal<boolean> The fill has passed it.
return function(at, covered)
    return row {
        width = "fill",
        height = "fill",
        visible = util.lift(at, function(share) return share ~= nil and share ~= false end),
        children = {
            rect {
                width = util.lift(at, function(share) return util.percent(share or 0) end),
                animate = { width = theme.motion.plate },
            },
            rect {
                width = 2,
                height = "fill",
                background = util.choose(covered, theme.with_opacity(theme.BG, theme.opacity.disabled),
                    theme.with_opacity(theme.FG, theme.opacity.disabled)),
            },
        },
    }
end

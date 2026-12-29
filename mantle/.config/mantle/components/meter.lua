-- A percentage bar. Signals resolve before property parsing, so a "45%" `width` makes a live fill.
-- `opts.indeterminate` swaps the fill for a short segment sweeping the track, for work with no total yet.
local theme = require("config.theme")
local util = require("lib.util")

---@param percent number|Bound 0 to 100, clamped.
---@param color Color|Bound
---@param height? integer
---@param opts? { indeterminate?: Signal<boolean>, track?: integer, radius?: integer } `radius` defaults to a pill. `track` is the bar's width for `indeterminate`, a panel's without it.
return function(percent, color, height, opts)
    height = height or theme.meter_height
    local radius = opts and opts.radius or height / 2
    local indeterminate = opts and opts.indeterminate
    local width = util.lift(percent, function(value)
        -- Keep small increments visible on long countdowns.
        return string.format("%.3f%%", math.max(0, math.min(100, value)))
    end)
    local animate = { width = theme.animation_ms }
    if indeterminate then
        width = computed({ indeterminate, width }, function(on, fill) return on and "30%" or fill end)
        -- A `translate`: a size that never settles makes the panel around it snap when it resizes.
        local far = { x = math.floor((opts and opts.track or theme.panel_width - 2 * theme.spacing.lg) * 0.7) }
        local sweep = {
            translate = {
                duration = 900, easing = "in_out_cubic", keyframes = { { x = 0 }, far, { x = 0 } }, loops = "infinite",
            }
        }
        animate = util.choose(indeterminate, sweep, animate)
    end
    return row {
        width = "fill",
        height = height,
        align_v = "center",
        background = theme.TRACK,
        radius = radius,
        children = { rect {
            width = width,
            height = "fill",
            background = color,
            radius = radius,
            animate = animate,
        } },
    }
end

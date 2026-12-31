-- Details unfold below a stable heading. Placement stays with the caller.
local theme = require("config.theme")
local util = require("lib.util")

---@param heading Node
---@param details Node
---@param expanded Signal<boolean>
---@param opts { slot: string, spacing?: integer, visible?: boolean|Bound, shown?: Signal<boolean>, foot?: boolean|Bound } `foot` as `panel_row`'s.
return function(heading, details, expanded, opts)
    local bounds = geometry(opts.slot .. "-details")
    details.geometry = bounds
    -- Lists pass a persistent `shown`: a delay recreated during collapse would forget the open state.
    details.visible = opts.shown or util.linger(expanded, theme.motion.resize.duration)
    local spacing = opts.spacing or theme.spacing.xs
    return column {
        width = "fill",
        spacing = spacing > 0 and util.choose(expanded, spacing, 0) or 0,
        margin = util.lift(opts.foot or false, function(foot) return { bottom = foot and -theme.spacing.md or 0 } end),
        visible = opts.visible,
        animate = { spacing = theme.motion.resize, margin = theme.motion.resize },
        children = { heading, rect {
            -- Not a measured rect: those wait for every other running size to settle.
            height = expanded:map(function(open) return not open and 0 or nil end),
            width = "fill",
            -- The clip keeps a row's ground and a field's ring, which reach past the content.
            margin = { left = -theme.spacing.md, right = -theme.spacing.md },
            padding = { left = theme.spacing.md, right = theme.spacing.md },
            clip = "box",
            -- A natural height has no value to close from.
            animate = computed({ expanded, bounds }, function(open, measured)
                local motion = theme.motion.resize
                return {
                    height = open and motion
                        or { duration = motion.duration, easing = motion.easing, from = measured.height }
                }
            end),
            children = { details },
        } },
    }
end

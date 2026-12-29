-- Measured details unfold below a stable heading. Placement stays with the caller.
local theme = require("config.theme")
local util = require("lib.util")

---@param heading Node
---@param details Node
---@param expanded Signal<boolean>
---@param opts { slot: string, spacing?: integer, visible?: boolean|Bound, shown?: Signal<boolean> }
return function(heading, details, expanded, opts)
    local bounds = geometry(opts.slot .. "-details")
    details.geometry = bounds
    -- Lists pass a persistent `shown`: a delay recreated during collapse would forget the open state.
    details.visible = opts.shown or util.linger(expanded, theme.motion.resize.duration)
    local spacing = opts.spacing or theme.spacing.xs
    return column {
        width = "fill",
        spacing = spacing > 0 and util.choose(expanded, spacing, 0) or 0,
        visible = opts.visible,
        animate = { spacing = theme.motion.resize },
        children = { heading, rect {
            height = computed({ expanded, bounds }, function(open, measured) return open and measured.height or 0 end),
            width = "fill",
            -- The clip keeps a row's ground and a field's ring, which reach past the content.
            margin = { left = -theme.spacing.md, right = -theme.spacing.md },
            padding = { left = theme.spacing.md, right = theme.spacing.md },
            clip = "box",
            animate = { height = theme.motion.resize },
            children = { details },
        } },
    }
end

local theme = require("config.theme")
local util = require("lib.util")

---@class InputOpts
---@field field Node The `textfield` node.
---@field slot? string Names its focus, so the ring follows it; for a form of several fields. Alone, a field always shows its ring, since it takes the keyboard as it appears.
---@field active? Signal<boolean> The ring, for a field that is seldom typed in.
---@field invalid? Signal<boolean> Red. The caller says what is wrong, in red words under it.
---@field height? integer Default one row.

---@param opts InputOpts
return function(opts)
    local field = opts.field
    field.width = field.width or "fill"
    -- The whole box takes the click.
    field.height = "fill"
    field.padding = field.padding or { left = theme.spacing.md, right = theme.spacing.md }
    field.font_size = field.font_size or theme.font.sm
    field.line_height = theme.line_height(field.font_size) / field.font_size
    field.foreground = field.foreground or theme.FG
    field.placeholder_color = field.placeholder_color or theme.DIM
    field.focus_ring = false
    local lit = opts.active or opts.slot and focused(opts.slot) or true
    field.focused = opts.slot and lit or nil
    local bad = opts.invalid or false
    return rect {
        width = "fill",
        height = opts.height or theme.control.lg,
        background = util.choose(bad, theme.RED_FILL, theme.WELL),
        radius = theme.radius.md,
        ring = computed({ bad, lit }, function(wrong, on)
            -- Inside the edge, where no fold or list cuts it.
            return {
                width = (on or wrong) and theme.border_width_medium or 0,
                offset = -theme.border_width_medium,
                color = wrong and theme.RED or theme.ACCENT,
            }
        end),
        animate = { background = theme.motion.hover },
        children = { field },
    }
end

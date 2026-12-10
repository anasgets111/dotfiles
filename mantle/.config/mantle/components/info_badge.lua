-- A bold label on a capsule. The ink is `text_contrast(ground)`, not `FG`, because these grounds are
-- filled swatches and white on peach is unreadable.
local theme = require("config.theme")
local cell = require("components.cell")
local util = require("lib.util")

---@param label string|Bound
---@param ground? Color The capsule's fill. Default `theme.GLASS_CONTROL`.
---@param opts? { visible?: boolean|Bound }
return function(label, ground, opts)
    ground = ground or theme.GLASS_CONTROL
    return row {
        height = theme.control.xs,
        align_v = "center",
        visible = (opts or {}).visible,
        padding = { left = theme.spacing.sm, right = theme.spacing.sm },
        radius = theme.control.xs / 2,
        background = ground,
        border_width = theme.border_width,
        border_color = theme.GLASS_BORDER,
        children = { cell(util.bold(label), theme.text_contrast(ground), theme.font.xs, {
            align = "center",
            align_v = "center",
        }) },
    }
end

-- A few small words on their own ground: a version, a key, a warning.
local theme = require("config.theme")
local cell = require("components.cell")

local INK = { dim = theme.DIM, warn = theme.PEACH, key = theme.FG }

---@param content string|Bound
---@param tone? "dim"|"warn"|"key" Default "dim".
---@param opts? { visible?: boolean|Bound }
return function(content, tone, opts)
    return rect {
        padding = { left = theme.spacing.xs, right = theme.spacing.xs },
        radius = theme.radius.sm / 2,
        align_v = "center",
        visible = opts and opts.visible,
        background = theme.FILL,
        children = { cell(content, INK[tone or "dim"], theme.font.xs) },
    }
end

local icons = require("config.icons")
local theme = require("config.theme")
local glyph = require("components.glyph")

local TURN = { rotate = { duration = 1000, easing = "linear", keyframes = { 0, 360 }, loops = "infinite" } }

---@param visible boolean|Bound
---@param size integer
---@param color? Color|Bound
return function(visible, size, color)
    return glyph(icons.refresh, color or theme.DIM, size, {
        align = "center",
        align_v = "center",
        visible = visible,
        animate = TURN,
    })
end

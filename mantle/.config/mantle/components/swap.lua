-- Crossfades content that changes: the old node shrinks out as the new one grows in. `build(value)`
-- makes the node for one value; it is keyed by that value, so a repeat keeps its node.
local theme = require("config.theme")
local util = require("lib.util")

local SHRUNK = 0.6
local SWAP = {
    foreground = theme.animation_ms,
    opacity = { duration = theme.animation_ms, easing = "out_cubic", from = 0 },
    scale = { duration = theme.animation_ms, easing = "out_cubic", from = SHRUNK },
    exit = { duration = theme.animation_fast_ms, easing = "in_quad", opacity = 0, scale = SHRUNK },
}

---@param content any|Bound
---@param build fun(value: any): table
---@param box? table Size and placement for the stacking box both nodes share.
return function(content, build, box)
    box = box or {}
    box.children = util.lift(content, function(value)
        local node = build(value)
        node.id = "swap-" .. tostring(value)
        node.opacity, node.scale, node.animate = 1, 1, SWAP
        return { node }
    end)
    return rect(box)
end

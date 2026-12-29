-- A section label, with a value at its far end, over its control.
local theme = require("config.theme")
local section_header = require("components.section_header")

---@param label string|Bound
---@param value string|Bound|nil
---@param child Node
---@param visible? boolean|Bound
return function(label, value, child, visible)
    return column {
        width = "fill",
        spacing = theme.spacing.xs,
        visible = visible,
        children = { section_header(label, { trailing = value }), child },
    }
end

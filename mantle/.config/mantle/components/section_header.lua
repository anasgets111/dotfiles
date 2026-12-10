-- Small dim uppercase section label. Padding on top only is headroom, so the label sits tight
-- against the list it introduces. `busy` adds a spinner after the label, such as a scan in flight.
local theme = require("config.theme")
local util = require("lib.util")
local spinner = require("components.spinner")

---@param content string|Bound
---@param busy? Signal<boolean>
return function(content, busy)
    local label = text {
        content = util.lift(content, function(label)
            return { { text = label:upper(), bold = true } }
        end),
        foreground = theme.DIM,
        font_size = theme.font.xs,
        height = theme.section_header_height,
        padding = { top = theme.spacing.xs },
    }
    if busy == nil then
        return label
    end
    return row {
        width = "fill",
        spacing = theme.spacing.xs,
        align_v = "center",
        children = { label, spinner(busy, theme.icon.sm) },
    }
end

-- Small dim uppercase section label. Padding on top only is headroom, so the label sits tight
-- against the list it introduces. `busy` adds a spinner after the label, such as a scan in flight;
-- `note` puts a dim value at the far end, in the label's box so the two share a baseline.
local theme = require("config.theme")
local util = require("lib.util")
local spinner = require("components.spinner")

local function box(content, fill)
    return text {
        content = content,
        foreground = theme.DIM,
        font_size = theme.font.xs,
        height = theme.section_header_height,
        padding = { top = theme.spacing.xs },
        width = fill and "fill" or nil,
        text_align = fill and "end" or nil,
    }
end

---@param content string|Bound
---@param busy? Signal<boolean>
---@param note? string|Bound
return function(content, busy, note)
    local label = box(util.lift(content, function(label)
        return { { text = label:upper(), bold = true } }
    end))
    if busy == nil and note == nil then
        return label
    end
    local children = { label }
    if busy then children[#children + 1] = spinner(busy, theme.icon.sm) end
    if note then children[#children + 1] = box(note, true) end
    return row { width = "fill", spacing = theme.spacing.xs, align_v = "center", children = children }
end

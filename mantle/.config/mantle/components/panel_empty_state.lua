-- A list or panel with nothing in it: `opts.icon` over the words, and a button when something can be done.
-- Without an icon it is one line, since a bare dim `cell` reads as a load failure.
local theme = require("config.theme")
local cell = require("components.cell")
local glyph = require("components.glyph")

---@param message string|Bound
---@param visible boolean|Bound
---@param opts? { icon?: string|Bound|table, action?: Node, bottom?: integer }
return function(message, visible, opts)
    opts = opts or {}
    local lines = {}
    local mark = opts.icon
    if type(mark) == "table" then
        lines[#lines + 1] = mark
    elseif mark then
        lines[#lines + 1] = glyph(mark, theme.DIM, theme.icon.xl, { align = "center" })
    end
    lines[#lines + 1] = cell(message, theme.DIM, theme.font.sm,
        { width = "fill", align = "center", wrap = "word", max_lines = 3 })
    if opts.action then
        opts.action.align_h = "center"
        lines[#lines + 1] = opts.action
    end
    return column {
        width = "fill",
        min_height = opts.icon and theme.panel_empty_height or theme.control.lg,
        align_v = "center",
        margin = { bottom = opts.bottom or 0 },
        spacing = theme.spacing.sm,
        visible = visible,
        children = lines,
    }
end

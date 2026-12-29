-- A small dim label over the rows it names. `busy` adds a spinner after it, such as a scan in flight, and
-- `trailing` a control or a dim value at the far end.
local theme = require("config.theme")
local util = require("lib.util")
local cell = require("components.cell")
local spinner = require("components.spinner")

---@param content string|Bound
---@param opts? { top?: integer, busy?: Signal<boolean>, trailing?: Node|string|Bound } `top` is the room above: `theme.spacing.xl` in a panel without spacing of its own.
return function(content, opts)
    opts = opts or {}
    local trailing = opts.trailing
    local children = { cell(util.lift(content, function(label) return (label:gsub("^%l", string.upper)) end), theme.DIM,
        theme.font.xs, { bold = true, align_v = "center" }) }
    if opts.busy then children[#children + 1] = spinner(opts.busy, theme.icon.sm) end
    if trailing then
        children[#children + 1] = rect { width = "fill" }
        children[#children + 1] = type(trailing) == "table" and trailing
            or cell(trailing, theme.DIM, theme.font.xs, { align_v = "center" })
    end
    return row {
        width = "fill",
        min_height = theme.section_header_height,
        margin = { top = opts.top or 0 },
        padding = { bottom = theme.spacing.xs },
        spacing = theme.spacing.sm,
        align_v = "center",
        children = children,
    }
end

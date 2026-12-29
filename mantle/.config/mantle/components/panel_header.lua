-- A panel's title row: the name, then its controls. A modal also gives it an icon plate and a state line.
local theme = require("config.theme")
local cell = require("components.cell")
local glyph = require("components.glyph")
local icons = require("config.icons")
local panel_action_icon = require("components.panel_action_icon")

---@class PanelHeaderOpts
---@field title string|Bound
---@field subtitle? string|Bound One line of state under the title, such as "Connected to Home" or "Off".
---@field icon? string|Bound A `config/icons.lua` glyph on a plate. Needs `accent`.
---@field accent? Color The glyph's colour, and its plate's at a low opacity.
---@field trailing? Node[] Controls at the far edge, in order.
---@field on_close? fun() Adds a ghost close icon after `trailing`, the same weight as the other verbs there. Requires `close_slot`.
---@field close_slot? string Unique hover slot for the close button; required with `on_close`.
---@field title_size? integer The title's font size. Default `theme.font.md`, a bar panel's; a modal's is `theme.font.lg`.
---@field subtitle_size? integer Default `theme.font.xs`; a modal's is `sm`.
---@field bottom? integer The room below: `theme.spacing.lg` in a panel without spacing of its own.

---@param opts PanelHeaderOpts
return function(opts)
    local children = {}
    if opts.icon then
        children[#children + 1] = rect {
            width = theme.control.lg,
            height = theme.control.lg,
            radius = theme.radius.md,
            background = theme.with_opacity(assert(opts.accent, "panel_header icon requires accent"), theme.opacity.subtle),
            align_v = "center",
            children = { glyph(opts.icon, opts.accent, math.floor(theme.control.lg * 0.55), {
                align = "center",
                align_v = "center",
                font_variations = theme.symbol_axes.filled,
            }) },
        }
    end

    local lines = { cell(opts.title, theme.FG, opts.title_size or theme.font.md, { bold = true, width = "fill" }) }
    if opts.subtitle then
        lines[#lines + 1] = cell(opts.subtitle, theme.DIM, opts.subtitle_size or theme.font.xs, { width = "fill" })
    end
    children[#children + 1] = column { width = "fill", align_v = "center", children = lines }

    for _, control in ipairs(opts.trailing or {}) do
        control.align_v = control.align_v or "center"
        children[#children + 1] = control
    end
    if opts.on_close then
        local close_slot = assert(opts.close_slot, "panel_header on_close requires close_slot")
        children[#children + 1] = panel_action_icon(icons.close, opts.on_close, { slot = close_slot })
    end

    return row {
        width = "fill",
        min_height = theme.control.sm,
        margin = { bottom = opts.bottom or 0 },
        spacing = theme.spacing.sm,
        align_v = "center",
        children = children,
    }
end

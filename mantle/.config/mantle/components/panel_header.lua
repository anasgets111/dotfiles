-- A panel's title row: the name, then its controls. A panel not rebuilt yet also gives it an icon plate and
-- state lines, which `components/hero.lua` replaces.
local theme = require("config.theme")
local util = require("lib.util")
local cell = require("components.cell")
local icons = require("config.icons")
local panel_action_icon = require("components.panel_action_icon")

---@class PanelHeaderOpts
---@field title string|Bound
---@field subtitle? string|Bound One line of state under the title, such as "Connected to Home" or "Off".
---@field detail? string|Bound A second state line under `subtitle`, such as the clock panel's daylight left.
---@field icon? string|Bound A `config/icons.lua` glyph on a plate; the plate and glyph take `active`'s colour.
---@field initials? boolean `icon` is text such as initials, drawn in the text font.
---@field active? boolean|Bound Accent while true, dim while false. Default true. Ignored when `accent` is given.
---@field accent? Color|Bound The plate and glyph colour outright, for a subject whose state is not on/off. A live capture is red and a ready one accent, and neither is "off".
---@field trailing? Node[] Controls at the far edge, in order.
---@field on_close? fun() Adds a ghost close icon after `trailing`, the same weight as the other verbs there. Requires `close_slot`.
---@field close_slot? string Unique hover slot for the close button; required with `on_close`.
---@field title_size? integer The title's font size. Default `theme.font.md`, a bar panel's; a modal's is `theme.font.lg`.
---@field subtitle_size? integer Default `theme.font.xs`; a modal's is `sm`.
---@field bottom? integer The room below: `theme.spacing.lg` in a panel without spacing of its own.

---@param opts PanelHeaderOpts
return function(opts)
    local active = opts.active == nil or opts.active
    ---@type Color|Signal
    local accent = opts.accent or util.choose(active, theme.ACCENT, theme.DIM)
    -- An explicit accent's plate is the same colour at reduced opacity, so callers supply one, not a pair.
    ---@type Color|Signal
    local plate = opts.accent == nil and util.choose(active, theme.ACCENT_SUBTLE, theme.FILL)
        or util.lift(accent, function(colour)
            return theme.with_opacity(colour, theme.opacity.subtle)
        end)

    local children = {}
    if opts.icon then
        children[#children + 1] = rect {
            width = theme.control.lg,
            height = theme.control.lg,
            radius = theme.radius.md,
            background = plate,
            animate = { background = theme.animation_ms },
            align_v = "center",
            children = { cell(opts.icon, accent, math.floor(theme.control.lg * 0.55), {
                align = "center",
                align_v = "center",
                font = not opts.initials and theme.symbol_font or nil,
                font_variations = not opts.initials and (opts.accent and theme.symbol_axes.filled
                    or util.choose(active, theme.symbol_axes.filled, theme.symbol_axes.outline)) or nil,
                animate = { foreground = theme.animation_ms },
            }) },
        }
    end

    local lines = { cell(opts.title, theme.FG, opts.title_size or theme.font.md, { bold = true, width = "fill" }) }
    if opts.subtitle then
        lines[#lines + 1] = cell(opts.subtitle, theme.DIM, opts.subtitle_size or theme.font.xs, { width = "fill" })
    end
    if opts.detail then
        lines[#lines + 1] = cell(opts.detail, theme.DIM, opts.subtitle_size or theme.font.xs,
            { width = "fill", visible = util.lift(opts.detail, function(text) return text ~= "" end) })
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

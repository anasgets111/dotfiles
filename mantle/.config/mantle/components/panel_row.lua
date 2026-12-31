-- A panel's line: an icon, a name with an optional dim note beside it or a line under it, what it is worth
-- at the right edge, and a control. Its ground reaches past the content on both sides, so names stay on the
-- panel's own edge.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local cell = require("components.cell")
local glyph = require("components.glyph")
local reveal = require("components.reveal")

-- A long value ends in dots and leaves the name its room.
local VALUE_WIDTH = math.floor(theme.panel_width * 0.6)

-- Typed like `components/cell.lua`. Without these shapes a `list` `each`'s `any` reaches
-- `text.content` unchanged, a notification span array included.
---@class PanelRowOpts
---@field title string|TextRun[]|Bound
---@field note? string|Bound Dim words right after the name, which must then be plain text.
---@field subtitle? string|TextRun[]|Bound A small line under the name; the row grows to 48 px. Runs let a summary tint its parts, such as a hot CPU readout.
---@field icon? string|Bound A glyph drawn as text and recoloured with the row.
---@field leading? Node A composed leading slot in place of `icon`, such as an app's own icon.
---@field value? string|Bound Dim words at the right edge.
---@field value_color? Color|Bound
---@field hint? string What a click does, in `value`'s place under the pointer.
---@field aside? Node A control before `value`, there only under the pointer.
---@field trailing? Node A control after `value`.
---@field chevron? boolean Says the row leads somewhere else.
---@field color? Color|Bound
---@field selected? Signal<boolean>
---@field opacity? number|Bound
---@field height? integer
---@field top? integer The room above.
---@field foot? boolean|Bound The last line of a bar panel: its ground then stops as near the bottom edge as the sides.
---@field title_size? integer Default `theme.font.sm`.
---@field slot? string Names the row's hover.
---@field visible? boolean|Bound
---@field expanded? Signal<boolean> A fold: a chevron that turns, and a click toggles it, or calls `on_activate` when it is not a state. Required when `details` is set.
---@field details? Node Unfolds under the row while `expanded` is true, outside the button. Needs `slot`.
---@field shown? Signal<boolean> `components/reveal.lua`'s, for a row a list rebuilds.
---@field on_activate? fun()

---@param opts PanelRowOpts
return function(opts)
    local expanded = opts.expanded
    if expanded and not opts.on_activate then
        opts.on_activate = function()
            local open = expanded --[[@as StateSignal<boolean>]]
            open:set(not open:get())
        end
    end
    local selected = opts.selected
    local base_color = opts.color or theme.FG
    local title_color = selected and computed({ selected, base_color }, function(is_selected, color)
        return is_selected and theme.ACCENT or color
    end) or base_color
    local hovered = (opts.on_activate and opts.slot) and hover(opts.slot) or nil

    -- One text, so a long name cuts the note before it reaches the right edge.
    local title = opts.note and {
        { text = util.name(opts.title) },
        { text = util.lift(opts.note, function(note) return note ~= "" and "  " .. note or "" end), color = theme.DIM },
    } or util.name(opts.title)
    local name = cell(title, title_color, opts.title_size, {
        width = "fill",
        bold = selected,
        animate = { foreground = theme.motion.hover },
    })
    local lines = { name }
    if opts.subtitle then
        lines[2] = cell(opts.subtitle, theme.DIM, theme.font.xs,
            {
                width = "fill",
                visible = util.lift(opts.subtitle, function(line) return line ~= "" end),
            })
    end

    local children = {}
    if opts.leading then
        children[#children + 1] = opts.leading
    elseif opts.icon then
        -- A glyph, not a themed icon, which `PaintStyle::Icon` cannot tint.
        children[#children + 1] = glyph(opts.icon, title_color, theme.icon.lg, {
            align_v = "center",
            width = theme.icon.lg + theme.spacing.xs,
            animate = { foreground = theme.motion.hover },
        })
    end
    children[#children + 1] = column { width = "fill", align_v = "center", children = lines }
    if opts.aside then
        opts.aside.visible, opts.aside.align_v = hovered or false, "center"
        children[#children + 1] = opts.aside
    end
    if opts.value then
        local value = cell(opts.value, opts.value_color or theme.DIM, theme.font.sm,
            { align = "end", align_v = "center", max_width = VALUE_WIDTH })
        if opts.hint and hovered then
            local hint = cell(opts.hint, theme.FG, theme.font.sm, { align = "end", align_v = "center" })
            value.opacity, hint.opacity = util.choose(hovered, 0, 1), util.choose(hovered, 1, 0)
            value.animate, hint.animate = { opacity = theme.motion.hover }, { opacity = theme.motion.hover }
            value = rect { align_v = "center", children = { value, hint } }
        end
        children[#children + 1] = value
    end
    if opts.trailing then
        opts.trailing.align_v = opts.trailing.align_v or "center"
        children[#children + 1] = opts.trailing
    end
    if expanded or opts.chevron then
        local chevron = glyph(icons.chevron_right, theme.DIM, theme.icon.sm, { align_v = "center" })
        -- The glyph's own blank side, so its stroke ends where the words above it do.
        chevron.margin = { right = -theme.spacing.xs }
        if expanded then
            chevron.rotate, chevron.animate = util.choose(expanded, 90, 0), { rotate = theme.motion.resize }
        end
        children[#children + 1] = chevron
    end

    local ground = selected and util.choose(selected, theme.ACCENT_LIGHT, theme.CLEAR)
        or hovered and util.choose(hovered, theme.FILL, theme.CLEAR) or nil
    local control = row {
        hover = hovered,
        width = "fill",
        height = opts.height or opts.subtitle and theme.control.xl or theme.control.lg,
        margin = util.lift(not opts.details and opts.foot or false, function(foot)
            return {
                left = -theme.spacing.md,
                right = -theme.spacing.md,
                top = opts.top or 0,
                bottom = foot and
                    -theme.spacing.md or 0,
            }
        end),
        padding = { left = theme.spacing.md, right = theme.spacing.md },
        spacing = theme.spacing.sm,
        align_v = "center",
        radius = theme.radius.md,
        visible = opts.details == nil and opts.visible or nil,
        opacity = opts.opacity,
        background = ground,
        animate = { background = theme.motion.hover, opacity = theme.motion.hover },
        on_click = opts.on_activate and util.on_left(opts.on_activate) or nil,
        children = children,
    }
    if opts.details == nil then
        return control
    end
    return reveal(control, opts.details, assert(expanded, "panel_row details require expanded"), {
        slot = assert(opts.slot, "panel_row details need a slot"),
        spacing = 0,
        visible = opts.visible,
        shown = opts.shown,
        foot = opts.foot,
    })
end

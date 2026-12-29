-- On/off switch for boolean writes, with the next capability snapshot as the only readback: `set`
-- gets the flipped value, and `on` shows what came of it.
--
-- A pill that says its state in a word, so it reads as "Bluetooth · On" beside a title. Fixed width,
-- so "On" and "Off" do not shift the row.
local theme = require("config.theme")
local util = require("lib.util")
local cell = require("components.cell")

-- A light tint, so Off stands out on glass, on a hovered row and on the selected plate alike.
local OFF, OFF_HOVER = theme.with_opacity(theme.FG, theme.opacity.subtle),
    theme.with_opacity(theme.FG, theme.opacity.light)

---@param on Signal<boolean>
---@param set fun(on: boolean)
---@param slot string A `hover` slot unique to this switch.
---@param opts? { visible?: boolean|Bound, words?: string|Bound } `words` in place of On and Off, for a switch with more states.
return function(on, set, slot, opts)
    local hovered = hover(slot)
    local words = opts and opts.words
    return rect {
        width = not words and theme.control_width_lg or nil,
        min_width = theme.control_width_lg,
        padding = words and { left = theme.spacing.md, right = theme.spacing.md } or nil,
        height = theme.control.sm,
        align_v = "center",
        radius = theme.control.sm / 2,
        visible = opts and opts.visible,
        hover = hovered,
        background = util.tint(on, hovered)(theme.ACCENT_MEDIUM, theme.ACCENT_LIGHT, OFF_HOVER, OFF),
        animate = { background = theme.motion.hover },
        on_click = util.on_left(function() set(not on:get()) end),
        children = { cell(words or util.choose(on, "On", "Off"), util.choose(on, theme.ACCENT, theme.DIM), theme.font.xs, {
            bold = true, width = not words and "fill" or nil, align = "center", align_v = "center", animate = { foreground = theme.motion.hover },
        }) },
    }
end

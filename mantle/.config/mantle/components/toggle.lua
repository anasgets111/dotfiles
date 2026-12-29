-- On/off switch for boolean writes, with the next capability snapshot as the only readback: `set`
-- gets the flipped value, and `on` shows what came of it.
--
-- A pill that says its state in a word, so it reads as "Bluetooth · On" beside a title. Fixed width,
-- so "On" and "Off" do not shift the row.
local theme = require("config.theme")
local util = require("lib.util")
local cell = require("components.cell")

---@param on Signal<boolean>
---@param set fun(on: boolean)
---@param slot string A `hover` slot unique to this switch.
---@param opts? { visible?: boolean|Bound }
return function(on, set, slot, opts)
    local hovered = hover(slot)
    return rect {
        width = theme.control_width_lg,
        height = theme.control.sm,
        align_v = "center",
        radius = theme.control.sm / 2,
        visible = opts and opts.visible,
        hover = hovered,
        background = util.tint(on, hovered)(theme.ACCENT_LIGHT, theme.ACCENT_LIGHT, theme.FILL_HOVER, theme.FILL),
        animate = { background = theme.motion.hover },
        on_click = util.on_left(function() set(not on:get()) end),
        children = { cell(util.choose(on, "On", "Off"), util.choose(on, theme.ACCENT, theme.DIM), theme.font.xs, {
            bold = true, width = "fill", align = "center", align_v = "center", animate = { foreground = theme.motion.hover },
        }) },
    }
end

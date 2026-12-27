-- On/off switch for boolean writes, with the next capability snapshot as the only readback. Takes
-- the raw signal plus `read` (the caller knows which field), and hands `on_change` the flipped value.
--
-- A pill that says its state in a word, so it reads as "Bluetooth · On" beside a title. A thumb
-- track said nothing about what it switched. Fixed width, so "On" and "Off" do not shift the row.
local theme = require("config.theme")
local util = require("lib.util")
local switch = require("components.switch")

---@param slot string A `hover` slot unique to this switch.
return function(signal, read, on_change, slot)
    local on = util.shown_when(signal, read)
    local node, label = switch(on, slot, function()
        on_change(not util.read_bool(signal:get(), read))
    end, {
        width = theme.control_width_lg,
        height = theme.control.sm,
        radius = theme.control.sm / 2,
    })
    node.children = { label(util.choose(on, "On", "Off"), theme.font.xs) }
    return rect(node)
end

-- On/off switch for boolean writes, with the next capability snapshot as the only readback: `set`
-- gets the flipped value, and `on` shows what came of it.
--
-- A pill that says its state in a word, so it reads as "Bluetooth · On" beside a title. A thumb
-- track said nothing about what it switched. Fixed width, so "On" and "Off" do not shift the row.
local theme = require("config.theme")
local util = require("lib.util")
local switch = require("components.switch")

---@param on Signal<boolean>
---@param set fun(on: boolean)
---@param slot string A `hover` slot unique to this switch.
return function(on, set, slot)
    local node, label = switch(on, slot, function()
        set(not on:get())
    end, {
        width = theme.control_width_lg,
        height = theme.control.sm,
        radius = theme.control.sm / 2,
    })
    node.children = { label(util.choose(on, "On", "Off"), theme.font.xs) }
    return rect(node)
end

local theme = require("config.theme")
local icons = require("config.icons")
local button = require("modules.bar.button")
local tooltip = require("components.tooltip")
local ui_state = require("lib.ui_state")

local KIND = "power"
local open = ui_state.panel_toggler(KIND)

return {
    indicator = button.new {
        slot = KIND,
        name = "Power",
        glyph = icons.power,
        -- A circle, as its capsule is.
        width = theme.bar_button_height,
        on = { left = open, right = open },
        open = ui_state.panel_showing(KIND),
    },
    tooltips = { tooltip { slot = KIND, panel = KIND, text = "Power" } },
}

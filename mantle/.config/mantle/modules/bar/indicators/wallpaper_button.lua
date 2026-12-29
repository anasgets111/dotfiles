local icons = require("config.icons")
local button = require("modules.bar.button")
local ui_state = require("lib.ui_state")
local wallpaper = require("lib.wallpaper")
local tooltip = require("components.tooltip")

local SLOT = "wallpaper"
local MODAL = "wallpaper_picker"

return {
    indicator = button.new {
        slot = SLOT,
        name = "Wallpapers",
        glyph = icons.wallpaper,
        on = {
            left = function() ui_state.toggle_modal(MODAL) end,
            right = wallpaper.randomize_all,
        },
        open = ui_state.modal_showing(MODAL),
    },
    tooltips = { tooltip { slot = SLOT, text = "Wallpapers", detail = "Right-click for a random one" } },
}

-- Left click opens the picker. Right click deals every screen a new file from the folder.
local icons = require("config.icons")
local icon_button = require("components.icon_button")
local ui_state = require("lib.ui_state")
local wallpaper = require("lib.wallpaper")
local tooltip = require("components.tooltip")

local SLOT = "wallpaper"

local wallpaper_button = icon_button(icons.wallpaper, nil, {
    slot = SLOT,
    accessible_name = "Wallpaper",
    flat = true,
    -- An action, not a state: it stays dim until the pointer reaches it.
    state = "off",
    selected = ui_state.modal_showing("wallpaper_picker"),
    on_buttons = {
        left = function() ui_state.toggle_modal("wallpaper_picker") end,
        right = wallpaper.randomize_all,
    },
})

local wallpaper_tooltip = tooltip({
    slot = SLOT,
    text = "Wallpaper",
    actions = { "click to pick", "right-click for a random one", "Super+Shift+W" },
})

return { indicator = wallpaper_button, tooltips = { wallpaper_tooltip } }

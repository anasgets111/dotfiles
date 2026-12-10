-- First on the bar so a config error cannot be pushed off its edge; it occupies no width unless
-- configuration failed, and matches its glyph neighbours so a failed bar keeps its shape.
--
-- Hover names the failure; click opens the whole log in `modules/global/rescue_details.lua`.
local theme = require("config.theme")
local icons = require("config.icons")
local icon_button = require("components.icon_button")
local tooltip = require("components.tooltip")
local ui_state = require("lib.ui_state")
local error_log = require("lib.rescue")

local SLOT = "rescue"

local indicator = icon_button(icons.warning, function()
    ui_state.toggle_modal("rescue")
end, {
    slot = SLOT,
    accessible_name = "Shell error",
    state = "override",
    reveal = theme.spacing.sm,
    background = theme.RED,
    selected = ui_state.modal_showing("rescue"),
    visible = error_log:map(function(text)
        return text ~= ""
    end),
})

local rescue_tooltip = tooltip({
    slot = SLOT,
    text = error_log:map(function(text)
        return text:match("^[^\n]*")
    end),
    max_width = theme.title_width,
    actions = { "click for the full error" },
})

return { indicator = indicator, tooltips = { rescue_tooltip } }

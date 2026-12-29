-- A config error, first on the bar so nothing can push it off the edge. A click opens the whole log in
-- `modules/global/rescue_details.lua`.
local theme = require("config.theme")
local icons = require("config.icons")
local button = require("modules.bar.button")
local tooltip = require("components.tooltip")
local ui_state = require("lib.ui_state")
local error_log = require("lib.rescue")

local SLOT = "rescue"
local shown = error_log:map(function(text) return text ~= "" end)

local function open() ui_state.toggle_modal("rescue") end

return {
    shown = shown,
    ground = theme.RED,
    indicator = button.new {
        slot = SLOT,
        name = "Shell error",
        glyph = icons.warning,
        filled = true,
        color = theme.text_contrast(theme.RED, theme.BG, theme.FG),
        on = { left = open, right = open },
        visible = shown,
    },
    tooltips = { tooltip {
        slot = SLOT,
        text = error_log:map(function(text) return text:match("^[^\n]*") end),
        max_width = theme.title_width,
        detail = "Click for the full error",
    } },
}

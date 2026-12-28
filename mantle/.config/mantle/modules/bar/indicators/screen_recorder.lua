local theme = require("config.theme")
local icons = require("config.icons")
local icon_button = require("components.icon_button")
local tooltip = require("components.tooltip")
local ui_state = require("lib.ui_state")
local recorder = require("lib.screen_recording")
local screen_recorder_panel = require("modules.bar.panels.screen_recorder_panel")

local SLOT = "screen_recorder"

local function live(icon, ground, label)
    return { icon = icon, state = "override", ink = theme.text_contrast(ground), ground = ground, label = label }
end
local LOOKS = {
    recording = live(icons.stop, theme.RED, "Recording"),
    paused = live(icons.record_paused, theme.PEACH, "Paused at"),
}
-- Filled but dim: a solid dot is the record mark, a ring would read as a radio. A capture still
-- starting shows it too.
local IDLE = { icon = icons.record_start, state = "on", ink = theme.DIM, ground = theme.CLEAR }
local look = recorder.mode:map(function(mode) return LOOKS[mode] or IDLE end)

local screen_recorder_module = icon_button(look:map(function(now) return now.icon end), nil, {
    slot = SLOT,
    accessible_name = "Screen recorder",
    flat = true,
    state = look:map(function(now) return now.state end),
    foreground = look:map(function(now) return now.ink end),
    background = look:map(function(now) return now.ground end),
    selected = ui_state.panel_showing(screen_recorder_panel.kind),
    on_buttons = {
        right = ui_state.panel_toggler(screen_recorder_panel.kind),
        left = recorder.toggle,
        middle = function() recorder.start() end,
    },
})

-- Two lines, state then actions: three buttons on one `font.xs` line is 400px wide.
local screen_recorder_tooltip = tooltip({
    slot = SLOT,
    text = computed({ look, recorder.elapsed_text }, function(now, elapsed)
        return now.label and now.label .. " " .. elapsed or "Not recording"
    end),
    actions = recorder.recording:map(function(up)
        if up then
            return { "click to stop", "right-click for options", "Shift+Print" }
        end
        return { "click to record a region", "middle-click for this screen", "right-click for options", "Shift+Print" }
    end),
})

return { indicator = screen_recorder_module, tooltips = { screen_recorder_tooltip } }

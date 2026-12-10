local theme = require("config.theme")
local icons = require("config.icons")
local icon_button = require("components.icon_button")
local tooltip = require("components.tooltip")
local ui_state = require("lib.ui_state")
local recorder = require("lib.screen_recording")
local screen_recorder_panel = require("modules.bar.panels.screen_recorder_panel")

local SLOT = "screen_recorder"

local state_of = computed({ recorder.recording, recorder.paused }, function(up, held)
    if not up then
        return "idle"
    end
    return held and "paused" or "recording"
end)

local screen_recorder_module = icon_button(state_of:map(function(current)
    if current == "recording" then
        return icons.stop
    end
    return current == "paused" and icons.record_paused or icons.record_start
end), nil, {
    slot = SLOT,
    accessible_name = "Screen recorder",
    flat = true,
    -- The idle dot stays filled but dim: a solid dot is the record mark, a ring would read as a radio.
    state = state_of:map(function(current) return current == "idle" and "on" or "override" end),
    foreground = state_of:map(function(current)
        return current == "idle" and theme.DIM
            or theme.text_contrast(current == "recording" and theme.RED or theme.PEACH)
    end),
    selected = ui_state.panel_showing(screen_recorder_panel.kind),
    background = state_of:map(function(current)
        return current == "recording" and theme.RED or current == "paused" and theme.PEACH or theme.CLEAR
    end),
    on_buttons = {
        right = function(rect) ui_state.toggle_panel(screen_recorder_panel.kind, rect) end,
        left = recorder.toggle,
        middle = function() recorder.start() end,
    },
})

-- Two lines, state then actions: three buttons on one `font.xs` line is 400px wide.
local screen_recorder_tooltip = tooltip({
    slot = SLOT,
    text = computed({ state_of, recorder.elapsed_text }, function(current, elapsed)
        if current == "idle" then
            return "Not recording"
        end
        return string.format("%s %s", current == "paused" and "Paused at" or "Recording", elapsed)
    end),
    actions = recorder.recording:map(function(up)
        if up then
            return { "click to stop", "right-click for options", "Shift+Print" }
        end
        return { "click to record a region", "middle-click for this screen", "right-click for options", "Shift+Print" }
    end),
})

return { indicator = screen_recorder_module, tooltips = { screen_recorder_tooltip } }

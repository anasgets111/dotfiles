-- A ring round a dot; while recording a red dot with the time beside it, peach while paused, and square under the
-- pointer, since a click then stops and saves.
local theme = require("config.theme")
local cell = require("components.cell")
local button = require("modules.bar.button")
local tooltip = require("components.tooltip")
local ui_state = require("lib.ui_state")
local recorder = require("lib.screen_recording")
local screen_recorder_panel = require("modules.bar.panels.screen_recorder_panel")

local SLOT = "screen_recorder"
local open = ui_state.panel_toggler(screen_recorder_panel.kind)
-- As wide as its widest digits: a button that changes size as the second ticks loses the click it was under.
local time_width = recorder.elapsed_text:map(function(text)
    local _, colons = text:gsub(":", "")
    return math.ceil(theme.font.sm * (0.66 * (#text - colons) + 0.32 * colons))
end)
-- Odd or even as the ring round it, or it blurs on half pixels.
local DOT = theme.spacing.xs + (theme.spacing.lg - theme.spacing.xs) % 2
local function press(rect)
    if recorder.recording:get() then return recorder.stop() end
    open(rect)
end
local INK = { recording = theme.RED, paused = theme.PEACH }

return {
    indicator = button.new {
        slot = SLOT,
        name = "Screen recorder",
        content = {
            rect { width = theme.icon.md, height = theme.icon.md, align_v = "center", children = { rect {
                width = theme.spacing.lg,
                height = theme.spacing.lg,
                align_h = "center",
                align_v = "center",
                radius = computed({ recorder.recording, hover(SLOT) }, function(on, hot)
                    return on and hot and theme.spacing.xs or theme.spacing.lg / 2
                end),
                border_width = theme.border_width_medium,
                border_color = recorder.mode:map(function(mode) return INK[mode] or theme.FG end),
                background = recorder.mode:map(function(mode) return INK[mode] or theme.CLEAR end),
                animate = {
                    background = theme.motion.hover,
                    border_color = theme.motion.hover,
                    radius = theme.motion.hover,
                },
                children = { rect {
                    width = DOT,
                    height = DOT,
                    align_h = "center",
                    align_v = "center",
                    radius = DOT / 2,
                    background = recorder.mode:map(function(mode) return INK[mode] or theme.FG end),
                    animate = { background = theme.motion.hover },
                } },
            } } },
            cell(recorder.elapsed_text, theme.FG, theme.font.sm, {
                bold = true, align = "center", align_v = "center", visible = recorder.recording, width = time_width,
            }),
        },
        on = { left = press, right = open, middle = function() recorder.start() end },
        open = ui_state.panel_showing(screen_recorder_panel.kind),
    },
    tooltips = { tooltip {
        slot = SLOT,
        lines = recorder.mode:map(function(mode)
            return mode == "recording" and { "Recording", "Click to stop and save, right-click for Pause" }
                or mode == "paused" and { "Recording paused", "Click to stop and save, right-click for Resume" }
                or { "Record the screen", "Shift+Print for a region, middle-click for all of it" }
        end),
    } },
}

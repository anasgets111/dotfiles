-- A ring round a dot; while recording a red dot with the time beside it, peach while paused.
local theme = require("config.theme")
local cell = require("components.cell")
local button = require("modules.bar.button")
local tooltip = require("components.tooltip")
local ui_state = require("lib.ui_state")
local recorder = require("lib.screen_recording")
local screen_recorder_panel = require("modules.bar.panels.screen_recorder_panel")

local SLOT = "screen_recorder"
local open = ui_state.panel_toggler(screen_recorder_panel.kind)
-- Odd or even as the ring round it, or it blurs on half pixels.
local DOT = theme.spacing.xs + (theme.spacing.lg - theme.spacing.xs) % 2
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
                radius = theme.spacing.lg / 2,
                border_width = theme.border_width_medium,
                border_color = recorder.mode:map(function(mode) return INK[mode] or theme.FG end),
                background = recorder.mode:map(function(mode) return INK[mode] or theme.CLEAR end),
                animate = { background = theme.motion.hover, border_color = theme.motion.hover },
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
                bold = true, align = "end", align_v = "center", visible = recorder.recording,
            }),
        },
        on = { left = open, right = open, middle = function() recorder.start() end },
        open = ui_state.panel_showing(screen_recorder_panel.kind),
    },
    tooltips = { tooltip {
        slot = SLOT,
        lines = recorder.mode:map(function(mode)
            return mode == "recording" and { "Recording", "Click to pause or stop" }
                or mode == "paused" and { "Recording paused", "Click to go on or stop" }
                or { "Record the screen", "Middle-click to record all of it now" }
        end),
    } },
}

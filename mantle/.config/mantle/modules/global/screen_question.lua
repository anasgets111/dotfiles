-- "Keep these settings?" after a screen change, on every screen and above every window, since the change may have
-- cut or darkened the one Settings is on. It sits in the room above that window.
local theme = require("config.theme")
local util = require("lib.util")
local cell = require("components.cell")
local panel_card = require("components.panel_card")
local action_button = require("components.action_button")

local SECONDS = 15
local HEIGHT = theme.control.lg + 2 * theme.spacing.sm

-- Not for a safe answer to `new_screen`, which keeps itself.
local pending = computed({ mantle.outputs, state("new_screen_safe", false) }, function(outputs, safe)
    return outputs.pending ~= nil and not safe
end, false)
local left = util.hold(mantle.outputs:map(function(state)
    return state.pending and state.pending.seconds_left or nil
end), SECONDS)

local M = {}

--- Undoes an unanswered change. True when there was one.
function M.go_back()
    if not pending:get() then return false end
    mantle.outputs:revert()
    return true
end

M.surface = panel {
    id = "screen_question",
    namespace = "mantle-screen-question",
    layer = "overlay",
    anchor = { top = true },
    margin = { top = math.max(theme.spacing.xs, (theme.window_top - HEIGHT) // 2) },
    visible = util.linger(pending, theme.animation_ms),
    child = panel_card({ rect { width = "fill", height = "fill", children = {
        -- Heads for where this second ends, so it never stands still.
        rect {
            width = left:map(function(seconds) return util.percent((seconds - 1) / SECONDS) end),
            height = "fill",
            background = theme.ACCENT_LIGHT,
            animate = { width = { duration = 1000, easing = "linear" } },
        },
        row {
            width = "fill",
            height = "fill",
            align_v = "center",
            spacing = theme.spacing.sm,
            padding = { left = theme.spacing.xl, right = theme.spacing.md },
            children = {
                cell(left:map(function(seconds) return "Keep these settings? They go back in " .. seconds .. " s" end), theme.FG,
                    theme.font.sm, { bold = true, width = "fill", align_v = "center" }),
                action_button("Go back", M.go_back, "screen-question-back", { tone = "text" }),
                action_button("Keep", function() mantle.outputs:keep() end, "screen-question-keep", { tone = "main" }),
            },
        },
    } } }, {
        width = theme.tile_width * 4,
        height = HEIGHT,
        tone = "dialog",
        padding = 0,
        clip = "rounded",
        opacity = util.choose(pending, 1, 0),
        animate = { opacity = { duration = theme.animation_ms, from = 0 } },
    }),
}

return M

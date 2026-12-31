-- "Keep these settings?" after a screen change, on every screen and above every window, since the change may have
-- cut or darkened the one Settings is on. It sits in the room above that window. A change that fails says why there.
local theme = require("config.theme")
local util = require("lib.util")
local settings = require("lib.settings")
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

-- A change that was undone or, set by `new_screen`, refused. It goes by itself, as nothing hangs on it.
local failed = state("screen_change_failed", false)
local on_its_page = settings.showing("screens")
mantle.outputs:on_change(function(now, before)
    if now.error == nil then
        failed:set(false)
    elseif before and before.pending and not now.pending and not on_its_page:get() then
        failed:set(true)
    end
end)
local expiry
local function count_down()
    if expiry then expiry:cancel() end
    expiry = failed:get() and timer(SECONDS * 1000, function() failed:set(false) end) or nil
end
failed:on_change(count_down)
-- A reload drops timers.
count_down()

local mode = computed({ pending, failed },
    function(asking, broken) return asking and "ask" or broken and "failed" or nil end)
local shown = mode:map(function(name) return name ~= nil end)
-- Held, so the card keeps its words while it fades.
local asks = util.is(util.hold(mode, "ask"), "ask")
local words = util.hold(computed({ mode, left, mantle.outputs }, function(name, seconds, outputs)
    return name and (outputs.error and settings.screen_problem(outputs.error)
        or "Keep these settings? They go back in " .. seconds .. " s")
end))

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
    visible = util.linger(shown, theme.animation_ms),
    child = panel_card({ rect { width = "fill", height = "fill", children = {
        -- Heads for where this second ends, so it never stands still.
        rect {
            width = computed({ left, asks }, function(seconds, on)
                return util.percent(on and (seconds - 1) / SECONDS or
                    0)
            end),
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
                cell(words, theme.FG, theme.font.sm,
                    { bold = true, width = "fill", align_v = "center", wrap = "word", max_lines = 2 }),
                action_button("Go back", M.go_back, "screen-question-back", { tone = "text", visible = asks }),
                action_button("Keep", function() mantle.outputs:keep() end, "screen-question-keep",
                    { tone = "main", visible = asks }),
                action_button("OK", function()
                    failed:set(false)
                    -- With nothing pending it only clears the error.
                    mantle.outputs:revert()
                end, "screen-question-ok", { visible = util.choose(asks, false, true) }),
            },
        },
    } } }, {
        width = theme.tile_width * 4,
        height = HEIGHT,
        tone = "dialog",
        padding = 0,
        clip = "rounded",
        opacity = util.choose(shown, 1, 0),
        animate = { opacity = { duration = theme.animation_ms, from = 0 } },
    }),
}

return M

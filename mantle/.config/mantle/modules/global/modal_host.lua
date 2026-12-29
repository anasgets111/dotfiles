-- One surface for the scrim, outside-click catcher and every modal: a surface per modal doubled the
-- scrim while cross-fading, and same-layer order is the compositor's, so a separate scrim ate clicks.
local theme = require("config.theme")
local util = require("lib.util")
local ui_state = require("lib.ui_state")
local modal = require("components.modal")
local panel_card = require("components.panel_card")
local scrim = require("components.scrim")

local launcher = require("modules.global.launcher")
local wallpaper_picker = require("modules.global.wallpaper_picker")
local settings = require("modules.global.settings")
local rescue_details = require("modules.global.rescue_details")

-- What the smallest screen leaves: a change on the Screens page can shrink one under the tokens.
local function room(side, taken, wanted)
    return mantle.screens:map(function(screens)
        local size = wanted
        for _, screen in ipairs(screens) do size = math.min(size, screen[side] - taken) end
        return math.max(1, size)
    end)
end

local modals = { launcher, wallpaper_picker, rescue_details }

-- A module that brings only its content: `{ kind, width, height, body, keyboard }`.
table.insert(modals, modal {
    kind = settings.kind,
    card = rect {
        width = room("width", 2 * theme.spacing.lg, settings.width),
        height = room("height", theme.bar_height + theme.window_top + theme.spacing.lg, settings.height),
        align_v = "start",
        margin = { top = theme.window_top },
        children = { panel_card({ settings.body }, {
            width = "fill", height = "fill", padding = 0, tone = "dialog",
        }) },
    },
})

local any_modal = ui_state.active_modal:map(function(kind)
    return kind ~= ""
end)

-- Only cards open or fading out are children: a hidden card would be frozen, not dropped.
local lingering = {}
-- Scrolls only: a state reset here would miss a switch between modals, so each modal resets its
-- state with `ui_state.on_modal_close`.
local reset = {}
for _, modal in ipairs(modals) do
    table.insert(lingering, util.linger(ui_state.modal_showing(modal.kind), theme.animation_ms))
    reset = util.concat(reset, modal.reset_on_close)
end

-- Mapped through the last card's exit fade. `keyboard_interactivity` reads the same signal: `none`
-- on a still-mapped host makes Hyprland refocus the last window, onto its workspace.
local shown = util.linger(any_modal, theme.animation_ms)

local function close()
    ui_state.close_modal(ui_state.active_modal:get())
end

local cards = computed(lingering, function(...)
    local open = {}
    for index, modal in ipairs(modals) do
        if select(index, ...) then
            table.insert(open, modal.node)
        end
    end
    return open
end)

return panel {
    id = "modal_host",
    -- Escape closes the top modal when no field takes it; a field with text clears first.
    on_escape = close,
    -- One instance, on the output the compositor picks at each show.
    output = "active",
    namespace = "mantle-modal-host",
    layer = "top",
    anchor = { top = true, bottom = true, left = true, right = true },
    visible = shown,
    reset_on_close = reset,
    -- Released by the unmap, costing `theme.animation_ms` of swallowed typing; a stray workspace
    -- switch is worse. `exclusive`, since a niri workspace switch hands an on-demand layer's keys to
    -- a window.
    keyboard_interactivity = util.choose(shown, "exclusive", "none"),
    child = rect {
        width = "fill",
        height = "fill",
        children = {
            -- Dims, not blurs: cards blur themselves, and a blur region cannot fade.
            scrim(any_modal),
            -- The catcher contains the cards rather than sitting under them: `hit::descend` stops at
            -- the first child containing the point.
            rect {
                width = "fill",
                height = "fill",
                pointer = ui_state.modal_pointer,
                cursor = "default",
                on_click = close,
                children = cards,
            },
        },
    },
}

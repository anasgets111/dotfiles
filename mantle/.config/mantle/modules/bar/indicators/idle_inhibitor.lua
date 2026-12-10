-- One circle shows session holds and adds a manual hold on click; right-click opens
-- `modules/global/idle_settings.lua`. The glyph swaps on the manual hold, since the cup means "I asked
-- for this". Only that manual hold takes the accent ground; an app's hold fills the glyph, and a tint
-- marks an old compositor answer.
local theme = require("config.theme")
local icons = require("config.icons")
local icon_button = require("components.icon_button")
local tooltip = require("components.tooltip")
local ui_state = require("lib.ui_state")
local idle = require("lib.idle")

local SLOT = "idle"
local mode = computed({ idle.manual, idle.inhibited }, function(manual, held)
    return manual and "override" or held and "on" or "off"
end)

-- The cup is a hold you made, the struck moon one an app made, the moon the screen sleeping as usual.
local GLYPH = { override = icons.awake, on = icons.idle_held, off = icons.idle }
local indicator = icon_button(mode:map(function(current) return GLYPH[current] end), nil, {
    slot = SLOT,
    accessible_name = "Keep awake",
    selected = ui_state.modal_showing("idle_settings"),
    flat = true,
    state = mode,
    background = computed({ mode, idle.unconfirmed }, function(current, uncertain)
        return uncertain and theme.ACCENT_SUBTLE or current == "override" and theme.ACCENT or theme.CLEAR
    end),
    on_buttons = {
        right = function() ui_state.toggle_modal("idle_settings") end,
        left = function() idle.set_manual(not idle.manual:get()) end,
    },
})

-- What holds it, then what happens next if nothing does.
local idle_tooltip = tooltip({
    slot = SLOT,
    text = computed({ idle.reasons, idle.inhibited, idle.stale }, idle.held_text),
    detail = computed({ idle.schedule, idle.arming, idle.manual, idle.enabled }, function(plan, arming, manual, on)
        if not on or plan.total == 0 then
            return ""
        end
        if manual then
            return "Held by you"
        end
        for _, entry in ipairs(plan.list) do
            if entry.key == arming.key then
                return string.format("%s in %s", entry.title, idle.clock(math.max(0, entry.delay - arming.elapsed)))
            end
        end
        return "Nothing is counting down"
    end),
    actions = idle.manual:map(function(manual)
        return { manual and "click to drop the hold" or "click to keep awake", "right-click for settings", "Super+Ctrl+P" }
    end),
})

return { indicator = indicator, tooltips = { idle_tooltip } }

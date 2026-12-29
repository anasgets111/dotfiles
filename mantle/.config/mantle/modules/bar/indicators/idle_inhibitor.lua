-- The cup: outlined while the PC may sleep, filled while something keeps it awake, in the accent when that
-- is you.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local button = require("modules.bar.button")
local tooltip = require("components.tooltip")
local ui_state = require("lib.ui_state")
local idle = require("lib.idle")

local SLOT = "idle"
local MODAL = "idle_settings"

local function holders(reasons, held, stale)
    if #reasons == 1 then
        return reasons[1] .. " is keeping this PC awake"
    elseif #reasons > 1 then
        return string.format("%s and %d more keep this PC awake", reasons[1], #reasons - 1)
    end
    return (held or stale) and "Something is keeping this PC awake" or nil
end

return {
    indicator = button.new {
        slot = SLOT,
        name = "Keep awake",
        glyph = icons.awake,
        filled = idle.inhibited,
        color = util.choose(idle.manual, theme.ACCENT, theme.FG),
        on = {
            left = function() idle.manual:set(not idle.manual:get()) end,
            right = function() ui_state.toggle_modal(MODAL) end,
        },
        open = ui_state.modal_showing(MODAL),
    },
    tooltips = { tooltip {
        slot = SLOT,
        text = computed({ idle.manual, idle.reasons, idle.inhibited, idle.stale, idle.schedule, idle.arming, idle.enabled },
            function(manual, reasons, held, stale, plan, arming, enabled)
                if manual then return "Always awake, until you click" end
                local next_up = enabled and util.find(plan.list, function(stage) return stage.key == arming.key end)
                return holders(reasons, held, stale)
                    or next_up and string.format("%s in %s", next_up.title, idle.clock(next_up.delay - arming.elapsed))
                    or "Nothing is keeping this PC awake"
            end),
        detail = idle.manual:map(function(manual)
            return (manual and "Click to let it sleep" or "Click to always keep awake") .. ", right-click for settings"
        end),
    } },
}

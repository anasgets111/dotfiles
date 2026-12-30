-- The cup: outlined while the PC may sleep, filled while something keeps it awake. In the accent it is you; an app
-- shows its own icon at the corner.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local button = require("modules.bar.button")
local glyph = require("components.glyph")
local tooltip = require("components.tooltip")
local settings = require("lib.settings")
local idle = require("lib.idle")

local SLOT = "idle"
local color = util.choose(idle.manual, theme.ACCENT, theme.FG)
-- Over the cup's corner and past it, so the button keeps its width and nothing beside it moves.
local BADGE = theme.icon.sm - 2
local face = rect {
    width = theme.icon.md,
    height = "fill",
    children = {
        glyph(icons.awake, color, theme.icon.md, {
            align = "center",
            align_v = "center",
            font_variations = util.choose(idle.inhibited, theme.symbol_axes.filled, theme.symbol_axes.outline),
        }),
        rect {
            align_h = "end",
            align_v = "end",
            margin = { right = -BADGE // 2, bottom = 1 },
            children = idle.holders:map(function(holders)
                local first = holders[1]
                if not first then return {} end
                return { first.icon and icon { name = { first.icon, "application-x-executable" }, size = BADGE }
                or rect {
                    width = BADGE,
                    height = BADGE,
                    radius = BADGE / 2,
                    background = theme.PEACH,
                    children = { glyph(first.glyph or icons.display, theme.CRUST, BADGE - 3,
                        { align = "center", align_h = "center", align_v = "center", font_variations = theme.symbol_axes.filled }) },
                } }
            end),
        },
    },
}

return {
    indicator = button.new {
        slot = SLOT,
        name = "Keep awake",
        content = { face },
        on = {
            left = function() idle.toggle_manual() end,
            right = function() settings.toggle("sleep") end,
        },
        open = settings.showing("sleep"),
    },
    tooltips = { tooltip {
        slot = SLOT,
        text = computed({ idle.manual, idle.holders, idle.held, idle.stale, idle.schedule, idle.arming, idle.enabled },
            function(manual, holders, held_, stale, plan, arming, enabled)
                if manual then return "Kept awake by you" end
                if held_ or stale then return "Kept awake by " .. idle.who(holders) end
                local next_up = enabled and util.find(plan.list, function(stage) return stage.key == arming.key end)
                return next_up and string.format("%s in %s", next_up.title, idle.clock(arming.left))
                    or "Nothing is keeping this PC awake"
            end),
        detail = computed({ idle.manual, idle.holders, idle.held, idle.stale }, function(manual, holders, held_, stale)
            local who = idle.who(holders)
            if manual then
                return held_ and "Click to stop. " .. who:gsub("^%l", string.upper) .. " will still keep it awake"
                    or "Until you click, right-click for settings"
            end
            return (held_ or stale) and (#holders > 1 and "Until they're done" or "Until it's done")
                .. ". Click to keep it awake yourself"
                or "Click to always keep awake, right-click for settings"
        end),
    } },
}

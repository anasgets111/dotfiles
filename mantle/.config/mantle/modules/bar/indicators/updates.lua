local theme = require("config.theme")
local util = require("lib.util")
local button = require("modules.bar.button")
local tooltip = require("components.tooltip")
local ui_state = require("lib.ui_state")
local service = require("lib.updates")

local open = ui_state.panel_toggler(service.KIND)
local running = util.is(service.phase, "running")

return {
    indicator = button.new {
        slot = service.KIND,
        name = "Updates",
        glyph = service.look:map(function(look) return look.icon end),
        color = service.look:map(function(look)
            return (look.tone == "red" or look.tone == "peach") and look.color or theme.FG
        end),
        spinning = running,
        dot = computed({ service.restart_due, running }, function(due, busy) return due and not busy end),
        on = { left = open, right = open },
        open = ui_state.panel_showing(service.KIND),
        -- Without a supported package manager it could only report its own failure.
        visible = mantle.updates:map(function(updates) return updates.package_manager ~= nil end, false),
    },
    tooltips = { tooltip {
        slot = service.KIND,
        panel = service.KIND,
        lines = service.look:map(function(look)
            local details = util.filter({ look.detail, look.warning, table.unpack(look.extras) }, function(line)
                return line ~= ""
            end)
            return { look.title, table.concat(details, "\n") }
        end),
    } },
}

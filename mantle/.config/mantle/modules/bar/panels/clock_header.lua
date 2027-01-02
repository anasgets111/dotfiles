-- A clock view's title row: its name, its controls and the way back to the messages.
local theme = require("config.theme")
local util = require("lib.util")
local icons = require("config.icons")
local ui = require("lib.notification_state")
local cell = require("components.cell")
local action_button = require("components.action_button")
local panel_header = require("components.panel_header")

---@param view string Names the row's hover slot.
---@param title string|Bound
---@param controls? Node[]
---@param rest? Node Stands where the way back does while no message waits.
return function(view, title, controls, rest)
    return panel_header {
        title = title,
        bottom = theme.spacing.sm,
        trailing = util.concat(controls, { rect {
            height = theme.control.md,
            children = {
                action_button(ui.count:map(tostring), function() ui.view:set("messages") end, "clock-back-" .. view, {
                    glyph = icons.bell_active,
                    visible = ui.count:map(function(count) return count > 0 end),
                }),
                rect {
                    align_v = "center",
                    visible = util.is(ui.count, 0),
                    children = { rest or cell("All caught up", theme.DIM, theme.font.sm) },
                },
            },
        } }),
    }
end

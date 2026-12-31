-- Do Not Disturb at the clock panel's foot.
local theme = require("config.theme")
local ui = require("lib.notification_state")
local cell = require("components.cell")
local segmented = require("components.segmented")

return row {
    width = "fill",
    spacing = theme.spacing.sm,
    margin = { top = theme.spacing.lg },
    children = {
        cell("Do Not Disturb", theme.FG, theme.font.sm, { width = "fill", align_v = "center" }),
        segmented {
            slot = "clock-dnd",
            hug = true,
            options = { "off", "sharing", "on" },
            labels = ui.DND,
            value = ui.dnd,
            on_select = ui.set_dnd,
        },
    },
}

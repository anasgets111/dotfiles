-- Do Not Disturb at the clock panel's foot: one choice over two settings, DND itself and the rule that mutes popups
-- while the screen is shared.
local theme = require("config.theme")
local store = require("lib.store")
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
            labels = { off = "Off", sharing = "While sharing", on = "On" },
            value = computed({ mantle.notifications, store.notifications_dnd_while_sharing }, function(payload, sharing)
                return payload.dnd and "on" or sharing and "sharing" or "off"
            end, "sharing"),
            on_select = function(mode)
                mantle.notifications:set_dnd(mode == "on")
                -- "On" keeps the sharing rule for when it is turned off again.
                if mode ~= "on" then store:set("notifications_dnd_while_sharing", mode == "sharing") end
            end,
        },
    },
}

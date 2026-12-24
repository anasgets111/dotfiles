-- A window's live picture over its icon and title. `props` is the column's own table: `width` plus
-- whatever makes the tile a control.
local theme = require("config.theme")
local util = require("lib.util")
local cell = require("components.cell")

local PADDING = theme.spacing.sm
local LABEL_HEIGHT = theme.control.xs

local M = {}

local function picture_height(width)
    return math.floor((width - 2 * PADDING) * 0.56)
end

function M.height(width)
    return picture_height(width) + LABEL_HEIGHT + theme.spacing.xs + 2 * PADDING
end

---@param window WindowEntry
function M.new(window, props)
    local app_icon = mantle.applications:map(function(applications)
        local app = util.app_entry(applications, window.app_id)
        return app and app.icon or "application-x-executable"
    end, "application-x-executable")
    props.height = M.height(props.width)
    props.padding = PADDING
    props.spacing = theme.spacing.xs
    props.accessible_name = window.title ~= "" and window.title or window.app_id
    props.children = {
        rect {
            width = "fill",
            height = picture_height(props.width),
            radius = theme.radius.sm,
            clip = "rounded",
            background = theme.GLASS_CONTENT,
            children = {
                -- niri up to 26.04 captures no windows, so the icon stands in; a later one paints over it.
                -- Elsewhere it would show through a translucent window.
                icon {
                    name = app_icon,
                    size = theme.launcher_icon,
                    align_h = "center",
                    align_v = "center",
                    visible = mantle.workspaces:map(function(workspaces)
                        return workspaces.compositor == "niri"
                    end, false),
                },
                capture { window = window.id, live = 15, fit = "contain", width = "fill", height = "fill" },
            },
        },
        row {
            width = "fill",
            height = LABEL_HEIGHT,
            spacing = theme.spacing.xs,
            children = {
                icon { name = app_icon, size = theme.icon.sm, align_v = "center" },
                cell(props.accessible_name, theme.FG, theme.font.xs, { width = "fill", align_v = "center" }),
            },
        },
    }
    return column(props)
end

return M

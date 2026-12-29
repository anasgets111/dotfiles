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

--- Whether the compositor gives pictures of windows; the engine does not say.
-- ponytail: niri does from the release after 26.04, and has no version here to tell by. Drop this with that one.
---@param workspaces WorkspacesState
function M.pictured(workspaces)
    return workspaces.compositor ~= "niri"
end

---@param window WindowEntry
---@param height integer
function M.picture(window, height)
    return rect {
        width = "fill",
        height = height,
        radius = theme.radius.sm,
        clip = "rounded",
        background = theme.FILL,
        children = {
            -- The icon stands in; elsewhere it would show through a translucent window.
            icon {
                name = util.app_icon(window, "application-x-executable"),
                size = theme.launcher_icon,
                align_h = "center",
                align_v = "center",
                visible = mantle.workspaces:map(function(workspaces) return not M.pictured(workspaces) end, false),
            },
            capture { window = window.id, live = 15, fit = "contain", width = "fill", height = "fill" },
        },
    }
end

---@param window WindowEntry
function M.new(window, props)
    local app_icon = util.app_icon(window, "application-x-executable")
    props.height = M.height(props.width)
    props.padding = PADDING
    props.spacing = theme.spacing.xs
    props.accessible_name = window.title ~= "" and window.title or window.app_id
    props.children = {
        M.picture(window, picture_height(props.width)),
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

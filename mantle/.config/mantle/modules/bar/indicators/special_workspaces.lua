local theme = require("config.theme")
local util = require("lib.util")
local icon_button = require("components.icon_button")
local tooltip = require("components.tooltip")

local SLOT = "special_workspaces"
local hovered_name = state("special_workspace_tooltip", "")

local function specials_of(workspaces)
    return (workspaces and workspaces.special) or {}
end

local function short_name(name)
    return name:gsub("^special:?", "")
end

local function special_button(special)
    local name = special.name
    local ground = hover("special-" .. name):map(function(is_hovered)
        if special.shown_on ~= nil then
            return theme.ACCENT
        end
        return is_hovered and theme.GLASS_CONTROL_HOVER or theme.GLASS_CONTROL
    end)
    -- `ground` already folds the pointer in, so it is both states.
    return icon_button(short_name(name):sub(1, 2):upper(), function()
        mantle.workspaces:toggle_special(name)
    end, {
        slot = "special-" .. name,
        accessible_name = short_name(name),
        art = util.app_icon(special),
        icon_size = theme.font.sm,
        radius = theme.item_radius,
        background = ground,
        background_hover = ground,
        on_hover = util.track_hover(hovered_name, name),
    })
end

local indicator = row {
    height = theme.item_height,
    align_v = "center",
    hover = hover(SLOT),
    visible = mantle.workspaces:map(function(workspaces)
        return #specials_of(workspaces) > 0
    end, false),
    children = {
        list {
            direction = "horizontal",
            spacing = theme.spacing.sm,
            align_v = "center",
            items = mantle.workspaces:map(specials_of, {}),
            each = special_button,
            key = function(special)
                return special.name
            end,
        },
    },
}

local special_tooltip = tooltip({
    slot = SLOT,
    group = hovered_name,
    group_prefix = "special-",
    text = util.hold(hovered_name):map(function(name)
        local short = short_name(name)
        return short ~= "" and short:sub(1, 1):upper() .. short:sub(2) or "Special workspace"
    end),
})

return { indicator = indicator, tooltips = { special_tooltip } }

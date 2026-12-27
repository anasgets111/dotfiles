local theme = require("config.theme")
local util = require("lib.util")
local icon_button = require("components.icon_button")
local preview = require("modules.bar.workspace_preview")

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
    return icon_button(util.first_letters(short_name(name), 2):upper(), function()
        preview.dismiss()
        mantle.workspaces:toggle_special(name)
    end, {
        slot = "special-" .. name,
        accessible_name = short_name(name),
        art = util.app_icon(special),
        icon_size = theme.font.sm,
        radius = theme.item_radius,
        background = ground,
        background_hover = ground,
    })
end

local indicator = row {
    height = theme.item_height,
    align_v = "center",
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

return { indicator = indicator }

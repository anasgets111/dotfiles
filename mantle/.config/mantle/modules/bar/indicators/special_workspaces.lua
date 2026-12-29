-- Hyprland's special workspaces, by their first two letters.
local theme = require("config.theme")
local util = require("lib.util")
local cell = require("components.cell")
local preview = require("modules.bar.workspace_preview")

-- Each one's clickable box takes the gap after it, the last one's the wider gap before the numbered strip.
local function specials_of(workspaces)
    local listed = workspaces.special or {}
    return util.map(listed, function(special)
        return util.with(special, "gap", special == listed[#listed] and theme.spacing.sm or theme.spacing.xs)
    end)
end

local function special_button(special)
    local name = special.name
    local short = name:gsub("^special:?", "")
    local slot = "special-" .. name
    local on = special.shown_on ~= nil
    local art = util.app_icon(special)
    return rect {
        width = theme.workspace_size + special.gap,
        height = "fill",
        hover = hover(slot),
        accessible_name = short,
        on_click = util.on_left(function()
            preview.dismiss()
            mantle.workspaces:toggle_special(name)
        end),
        children = { rect {
            width = theme.workspace_size,
            height = theme.workspace_size,
            align_h = "start",
            align_v = "center",
            radius = theme.workspace_size / 2,
            background = on and theme.ACCENT or util.choose(hover(slot), theme.FILL_HOVER, theme.FILL),
            animate = { background = theme.motion.hover },
            children = art:map(function(icon_name)
                return { icon_name ~= "" and icon {
                    name = icon_name, size = theme.icon.md, align_h = "center", align_v = "center",
                } or
                cell(util.first_letters(short, 2):upper(),
                    on and theme.text_contrast(theme.ACCENT, theme.BG, theme.FG) or theme.FG,
                    theme.font.xs, { bold = true, align = "center", align_v = "center" }) }
            end),
        } },
    }
end

return {
    indicator = list {
        direction = "horizontal",
        height = "fill",
        visible = mantle.workspaces:map(function(workspaces) return #specials_of(workspaces) > 0 end, false),
        items = mantle.workspaces:map(specials_of, {}),
        each = special_button,
        key = function(special) return special.name end,
    },
}

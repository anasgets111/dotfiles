local theme = require("config.theme")
local center = require("modules.bar.center_side")
local workspaces = require("modules.bar.indicators.workspace_strip")

-- A nested list is one capsule: its items drop their own circles and share one ground.
-- The workspace strip ends the left side, so its hover expansion grows into free space and moves nothing.
local LEFT = {
    "rescue", "power_menu",
    { "updates", "idle_inhibitor", "wallpaper_button", "screen_recorder" },
    "special_workspaces", "workspace_strip",
}
local RIGHT = {
    "privacy",
    { "volume",  "network", "bluetooth", "phone", "keyboard_layout", "battery" },
    { "sys_tray" }, "date_time",
}
local tooltips = {}

local function collect(names, into)
    for _, module in ipairs(names) do
        if type(module) == "table" then
            into[#into + 1] = row {
                height = theme.item_height,
                align_v = "center",
                padding = { left = theme.spacing.xs / 2, right = theme.spacing.xs / 2 },
                radius = theme.item_radius,
                background = theme.GLASS_CONTROL,
                border_width = theme.border_width,
                border_color = theme.GLASS_BORDER,
                children = collect(module, {}),
            }
        else
            local indicator = require("modules.bar.indicators." .. module)
            into[#into + 1] = indicator.indicator
            for _, tip in ipairs(indicator.tooltips or {}) do
                tooltips[#tooltips + 1] = tip
            end
        end
    end
    return into
end

local function side(names, name, align)
    -- Fill sides share the remainder; the centre measures each content-sized inner row.
    return row {
        width = "fill", height = "fill", align_h = align, align_v = "center",
        children = { row {
            geometry = geometry("bar-" .. name), height = "fill", align_v = "center",
            spacing = theme.spacing.sm, children = collect(names, {}),
        } },
    }
end

local indicator = row {
    width = "fill", height = theme.bar_height,
    background = theme.GLASS_SURFACE, compositor_blur = true,
    padding = { left = theme.spacing.md, right = theme.spacing.md },
    children = { side(LEFT, "left", "start"), center, side(RIGHT, "right", "end") },
}

return { indicator = indicator, tooltips = tooltips, drag_ghost = workspaces.drag_ghost }

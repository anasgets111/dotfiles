local theme = require("config.theme")
local util = require("lib.util")
local button = require("modules.bar.button")
local center = require("modules.bar.center_side")
local workspaces = require("modules.bar.indicators.workspace_strip")

-- A nested list is one capsule. The workspace strip ends the left side, so its hover expansion grows into
-- free space and moves nothing.
local LEFT = {
    { "rescue" }, { "power" },
    { "updates", "idle_inhibitor", "wallpaper_button", "screen_recorder" },
    "special_workspaces", "workspace_strip",
}
local RIGHT = {
    { "privacy" },
    { "volume",  "network", "bluetooth", "phone", "keyboard_layout", "battery" },
    { "sys_tray" }, { "date_time" },
}
local tooltips = { center.tooltip }

-- An indicator may colour its capsule with `ground`, and hide it with `shown`.
local function capsule(names, collect)
    local children = collect(names, {})
    local owner = require("modules.bar.indicators." .. names[1])
    -- A lone glyph's capsule is a circle.
    local edge = names[1] == "power" and (theme.item_height - theme.bar_button_width) / 2 or theme.spacing.xs
    return rect {
        height = "fill",
        visible = owner.shown and util.linger(owner.shown, theme.animation_ms),
        children = {
            rect {
                width = "fill",
                height = theme.item_height,
                align_v = "center",
                radius = theme.item_radius,
                background = owner.ground or theme.FILL,
                opacity = owner.shown and util.choose(owner.shown, 1, 0),
                animate = { opacity = theme.animation_ms },
            },
            row { height = "fill", padding = { left = edge, right = edge }, children = children },
        },
    }
end

local function collect(names, into)
    for _, module in ipairs(names) do
        if type(module) == "table" then
            into[#into + 1] = capsule(module, collect)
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
            geometry = geometry("bar-" .. name), hover = hover("bar-" .. name), height = "fill", align_v = "center",
            spacing = theme.spacing.sm, children = collect(names, {}),
        } },
    }
end

local contents = row {
    width = "fill", height = "fill",
    padding = { left = theme.spacing.md, right = theme.spacing.md },
    children = { side(LEFT, "left", "start"), center.indicator, side(RIGHT, "right", "end") },
}

local indicator = rect {
    width = "fill", height = theme.bar_height,
    background = theme.GLASS, compositor_blur = true,
    children = { button.plate(), contents },
}

return { indicator = indicator, tooltips = tooltips, drag_ghost = workspaces.drag_ghost }

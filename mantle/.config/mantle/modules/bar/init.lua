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

-- What differs between screens is a function of the output (`button.lua`).
local function on(output, items)
    return util.map(items, function(item) return type(item) == "function" and item(output) or item end)
end

-- An indicator may colour its capsule with `ground`, and hide it with `shown`.
local function capsule(names, collect)
    local children = collect(names, {})
    local owner = require("modules.bar.indicators." .. names[1])
    -- A lone glyph's capsule is a circle.
    local edge = names[1] == "power" and (theme.item_height - theme.bar_button_width) / 2 or theme.spacing.xs
    local visible = owner.shown and util.linger(owner.shown, theme.animation_ms)
    return function(output)
        return rect {
            height = "fill",
            visible = visible,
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
                row { height = "fill", padding = { left = edge, right = edge }, children = on(output, children) },
            },
        }
    end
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

local function side(output, items, name, align)
    -- Fill sides share the remainder; the centre measures each content-sized inner row.
    return row {
        width = "fill", height = "fill", align_h = align, align_v = "center",
        children = { row {
            geometry = geometry("bar-" .. name .. "-" .. output), hover = hover("bar-" .. name), height = "fill", align_v = "center",
            spacing = theme.spacing.sm, children = on(output, items),
        } },
    }
end

local left, right = collect(LEFT, {}), collect(RIGHT, {})

---@param output string
local function indicator(output)
    return rect {
        width = "fill", height = theme.bar_height,
        background = theme.GLASS, compositor_blur = true,
        children = { button.plate(output), row {
            width = "fill", height = "fill",
            padding = { left = theme.spacing.md, right = theme.spacing.md },
            children = {
                side(output, left, "left", "start"), center.indicator(output), side(output, right, "right", "end"),
            },
        } },
    }
end

return { indicator = indicator, tooltips = tooltips, drag_ghost = workspaces.drag_ghost }

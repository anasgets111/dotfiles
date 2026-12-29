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
local tooltips = {}

-- The gap between two capsules is half the one's and half the other's, and the screen's edge is the outermost one's,
-- so no point of the bar beside a button misses it.
local GAP = theme.spacing.sm
local HALF = GAP // 2

-- An indicator may colour its capsule with `ground`, and hide it with `shown`. `outer` holds what stands between it
-- and the screen's edge at its left, if that is where it stands.
local function capsule(names, collect, outer, before, after)
    local children = collect(names, {})
    local owner = require("modules.bar.indicators." .. names[1])
    local visible = owner.shown and util.linger(owner.shown, theme.animation_ms)
    if outer then
        local kept = { table.unpack(outer) }
        before = util.computed_or(kept, function(...)
            for _, there in ipairs({ ... }) do
                if there then return HALF end
            end
            return theme.spacing.md
        end)
        outer[#outer + 1] = visible or true
    end
    local pad = theme.spacing.xs
    local left = util.lift(before, function(gap) return gap + pad end)
    return function(output)
        return rect {
            height = "fill",
            visible = visible,
            children = {
                rect {
                    width = "fill",
                    margin = util.lift(before, function(gap) return { left = gap, right = after } end),
                    height = theme.item_height,
                    align_v = "center",
                    radius = theme.item_radius,
                    background = owner.ground or theme.FILL,
                    opacity = owner.shown and util.choose(owner.shown, 1, 0),
                    animate = { opacity = theme.animation_ms },
                },
                row { height = "fill", children = button.line(children, output, left, after + pad) },
            },
        }
    end
end

---@param edge? "left"|"right" The side of the screen `names` stands at; none inside a capsule.
local function collect(names, into, edge)
    local outer = edge == "left" and {} or nil
    for index, module in ipairs(names) do
        if type(module) == "table" then
            local after = index == #names and theme.spacing.md or type(names[index + 1]) == "table" and GAP - HALF or GAP
            into[#into + 1] = capsule(module, collect, outer, HALF, after)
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
            children = util.map(items, function(item) return type(item) == "function" and item(output) or item end),
        } },
    }
end

local left, right = collect(LEFT, {}, "left"), collect(RIGHT, {}, "right")

---@param output string
local function indicator(output)
    return rect {
        width = "fill", height = theme.bar_height,
        background = theme.GLASS, compositor_blur = true,
        children = { center.middle(output), button.plate(output), row {
            width = "fill", height = "fill",
            children = {
                side(output, left, "left", "start"), center.indicator(output), side(output, right, "right", "end"),
            },
        } },
    }
end

return { indicator = indicator, tooltips = tooltips, drag_ghost = workspaces.drag_ghost }

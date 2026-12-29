-- A phone in a ring of its charge, for the bar: hollow on battery, solid with a bolt cut out while it charges.
local theme = require("config.theme")
local util = require("lib.util")
local battery_lib = require("lib.battery")

-- Even sizes and whole steps, so the phone sits on whole pixels in the ring.
local SIZE, RING = theme.bar_button_height - 2, 2
local WIDTH, HEIGHT, LINE = 8, 14, 1.4
local TRACK = theme.with_opacity(theme.FG, 0.24)

local function box(inset, radius, hole)
    local left, top, right, bottom = inset, inset, WIDTH - inset, HEIGHT - inset
    return {
        { op = "M",      points = { WIDTH / 2, top }, hole = hole },
        { op = "corner", points = { right, top },     radius = radius },
        { op = "corner", points = { right, bottom },  radius = radius },
        { op = "corner", points = { left, bottom },   radius = radius },
        { op = "corner", points = { left, top },      radius = radius },
        { op = "Z",      points = {} },
    }
end
local SOLID, HOLLOW = box(0, 2), util.concat(box(0, 2), box(LINE, 0.8, true))
local BOLT = {
    { op = "M", points = { 5, 2 } }, { op = "L", points = { 1.4, 7.8 } }, { op = "L", points = { 3.6, 7.8 } },
    { op = "L", points = { 3, 12 } }, { op = "L", points = { 6.6, 6.2 } }, { op = "L", points = { 4.4, 6.2 } },
    { op = "Z", points = {} },
}

---@param level Signal<integer> 0 to 100.
---@param charging Signal<boolean>
---@param visible Signal<boolean>
return function(level, charging, visible)
    local function arc(color, trim)
        return path {
            width = SIZE,
            height = SIZE,
            stroke = color,
            stroke_width = RING,
            stroke_cap = "round",
            trim_end = trim,
            commands = { { op = "A", points = { SIZE / 2, SIZE / 2, (SIZE - RING) / 2, -90, 360 } } },
            animate = trim and { trim_end = theme.motion.resize, stroke = theme.motion.hover } or nil,
        }
    end
    -- The arc alone turns green: the phone keeps the bar's ink, and warns whole when it runs low.
    local low = computed({ level, charging },
        function(percent, on) return not on and battery_lib.tint(percent) or theme.FG end)
    local ink = computed({ low, charging }, function(color, on) return on and theme.GREEN or color end)
    return rect {
        width = SIZE,
        height = SIZE,
        align_v = "center",
        visible = visible,
        children = {
            arc(TRACK),
            arc(ink, level:map(function(percent) return percent / 100 end)),
            rect {
                width = WIDTH,
                height = HEIGHT,
                align_h = "center",
                align_v = "center",
                children = {
                    path { width = WIDTH, height = HEIGHT, fill = low, commands = util.choose(charging, SOLID, HOLLOW) },
                    path { width = WIDTH, height = HEIGHT, fill = theme.BG, commands = BOLT, visible = charging },
                },
            },
        },
    }
end

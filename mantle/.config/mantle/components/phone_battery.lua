-- A phone in a ring of its charge, for the bar. The whole icon takes one colour: green with a bolt while it charges.
local theme = require("config.theme")
local battery_lib = require("lib.battery")

-- Sizes odd or even as the bar's height: centred, an odd one in an even one lands on half pixels and blurs.
local ODD = theme.bar_height % 2
local SIZE, RING, TRACK = 20 + ODD, 2, 1.5
local WIDTH, HEIGHT = 10 - ODD, 14 - ODD
local TRACK_COLOR = theme.with_opacity(theme.FG, 0.36)
local BOLT = {
    { op = "M", points = { 5.5, 4 } }, { op = "L", points = { 1, 8.4 } }, { op = "L", points = { 3.7, 8.4 } },
    { op = "L", points = { 3.4, 12 } }, { op = "L", points = { 8, 7 } }, { op = "L", points = { 5.1, 7 } },
    { op = "Z", points = {} },
}

---@param level Signal<integer> 0 to 100.
---@param charging Signal<boolean>
---@param visible Signal<boolean>
return function(level, charging, visible)
    local function arc(color, thickness, trim)
        return path {
            width = SIZE,
            height = SIZE,
            stroke = color,
            stroke_width = thickness,
            stroke_cap = "round",
            trim_end = trim,
            commands = { { op = "A", points = { SIZE / 2, SIZE / 2, (SIZE - RING) / 2, -90, 360 } } },
            animate = trim and { trim_end = theme.motion.resize, stroke = theme.motion.hover } or nil,
        }
    end
    local ink = computed({ level, charging },
        function(percent, on) return on and theme.GREEN or battery_lib.tint(percent) or theme.FG end)
    return rect {
        width = SIZE,
        height = SIZE,
        align_v = "center",
        visible = visible,
        children = {
            arc(TRACK_COLOR, TRACK),
            arc(ink, RING, level:map(function(percent) return percent / 100 end)),
            rect {
                width = WIDTH,
                height = HEIGHT,
                align_h = "center",
                align_v = "center",
                radius = 3,
                background = ink,
                animate = { background = theme.motion.hover },
                children = {
                    rect { width = 4 - ODD, height = 1, align_h = "center", margin = { top = 2 }, background = theme.BG },
                    path { width = WIDTH, height = HEIGHT, fill = theme.BG, visible = charging, commands = BOLT },
                },
            },
        },
    }
end

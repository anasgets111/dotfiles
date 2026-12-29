-- What a capture takes and what it makes, drawn since no font has all six: a region, the screen or a window,
-- holding a picture for a screenshot or a ring for a recording. A 24 px drawing at any size.
local theme = require("config.theme")

-- Each frame as rounded boxes and lines, and the height its content centres on.
local FRAMES = {
    region = { box = { 3, 4, 18, 16, 3 }, dash = { 3.7, 3.1 }, middle = 12 },
    screen = { box = { 2.5, 3, 19, 14.5, 2.5 }, line = { 9, 21, 15, 21 }, middle = 10.3 },
    window = { box = { 3, 4, 18, 16, 3 }, line = { 3, 8.5, 21, 8.5 }, middle = 14.2 },
}

---@param frame "region"|"screen"|"window"
---@param content "picture"|"ring"
---@param size? integer Default `theme.icon.lg`.
---@param color? Color|Bound
return function(frame, content, size, color)
    size = size or theme.icon.lg
    local scale, look = size / 24, FRAMES[frame]
    local function line(width, commands, dash)
        for _, command in ipairs(commands) do
            for index, value in ipairs(command.points) do
                -- An arc's angles are no lengths.
                command.points[index] = command.op == "A" and index > 3 and value or value * scale
            end
            command.radius = command.radius and command.radius * scale
        end
        return path {
            width = size,
            height = size,
            stroke = color or theme.FG,
            stroke_width = width * scale,
            stroke_cap = "round",
            stroke_join = "round",
            stroke_dash = dash and { dash[1] * scale, dash[2] * scale } or nil,
            commands = commands,
        }
    end
    local x, y, width, height, radius = table.unpack(look.box)
    local layers = { line(2, {
        { op = "M",      points = { x + width / 2, y } },
        { op = "corner", points = { x + width, y },          radius = radius },
        { op = "corner", points = { x + width, y + height }, radius = radius },
        { op = "corner", points = { x, y + height },         radius = radius },
        { op = "corner", points = { x, y },                  radius = radius },
        { op = "Z",      points = {} },
    }, look.dash) }
    if look.line then
        local x1, y1, x2, y2 = table.unpack(look.line)
        layers[2] = line(2, { { op = "M", points = { x1, y1 } }, { op = "L", points = { x2, y2 } } })
    end
    local middle = look.middle
    layers[#layers + 1] = content == "ring" and line(2, { { op = "A", points = { 12, middle, 2.6, 0, 360 } } })
        or line(1.8, {
            { op = "M", points = { 7, middle + 2.4 } }, { op = "L", points = { 10.2, middle - 1.6 } },
            { op = "L", points = { 12.8, middle + 1.4 } }, { op = "L", points = { 14.4, middle - 0.2 } },
            { op = "L", points = { 17, middle + 2.4 } },
        })
    return rect { width = size, height = size, align_v = "center", children = layers }
end

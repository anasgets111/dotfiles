-- A scrolling node whose edge fades only while more of it lies past that edge.
local theme = require("config.theme")

local EDGE = theme.spacing.xl
local SOLID = { gradient = "linear", stops = { { 0, "#000000" }, { 1, "#000000" } } }

---@param view table The `list` or `column` that carries `scroll`.
---@param opts { name: string, content: Signal<number>, height?: Signal<number>, visible?: boolean|Bound } `name` is its scroll's; `content` its whole height; `height` the view's own, where it is known: a measured one is late while the view changes size.
return function(view, opts)
    local box = geometry(opts.name .. "-view")
    view.geometry = box
    -- Out to the ground a row paints past the content, which the viewport would cut.
    view.padding = { left = theme.spacing.md, right = theme.spacing.md }
    return rect {
        width = "fill",
        margin = { left = -theme.spacing.md, right = -theme.spacing.md },
        visible = opts.visible,
        mask = computed({ opts.height or box:map(function(rect) return rect.height end), scroll(opts.name), opts.content }, function(
            height, offset, content)
            -- Not measured yet: a guess would fade a whole short list.
            if height < 1 then return SOLID end
            local edge = math.min(0.5, EDGE / height)
            local function ink(hidden)
                -- Off by the last few pixels, so the end of the list is never left dim.
                return theme.with_opacity("#000000", 1 - (hidden - 1) / theme.spacing.xs)
            end
            return {
                gradient = "linear",
                stops = {
                    { 0, ink(offset) }, { edge, "#000000" }, { 1 - edge, "#000000" }, { 1, ink(content - height - offset) },
                }
            }
        end),
        children = { view },
    }
end

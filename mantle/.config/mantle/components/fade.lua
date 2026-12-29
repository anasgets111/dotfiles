-- A scrolling node whose edge fades only while more of it lies past that edge.
local theme = require("config.theme")

local EDGE = theme.spacing.xl

---@param view table The `list` or `column` that carries `scroll`.
---@param opts { name: string, content: Signal<number>, visible?: boolean|Bound } `name` is its scroll's; `content` its whole height.
return function(view, opts)
    local box = geometry(opts.name .. "-view")
    view.geometry = box
    -- Out to the ground a row paints past the content, which the viewport would cut.
    view.padding = { left = theme.spacing.md, right = theme.spacing.md }
    return rect {
        width = "fill",
        margin = { left = -theme.spacing.md, right = -theme.spacing.md },
        visible = opts.visible,
        mask = computed({ box, scroll(opts.name), opts.content }, function(rect, offset, content)
            local height = math.max(1, rect.height)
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

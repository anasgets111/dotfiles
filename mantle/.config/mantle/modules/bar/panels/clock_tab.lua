-- A button for one of the clock panel's views, lit while that is open.
local theme = require("config.theme")
local util = require("lib.util")
local ui = require("lib.notification_state")

---@param view "month"|"weather"|"system"
---@param name string For a screen reader.
---@param opts { width?: Length, height?: integer, rest?: Color } `rest` is its ground at rest.
---@param children fun(ink: fun(colour: Color|Signal): Signal<Color>): Node[] `ink` answers with the accent while the view is open, else with the colour given.
return function(view, name, opts, children)
    local open = util.is(ui.shown_view, view)
    local hovered = hover("clock-tab-" .. view)
    local rest = opts.rest or theme.FILL
    return row {
        width = opts.width or "fill",
        height = opts.height or theme.clock_tab_height,
        padding = { left = theme.spacing.md, right = theme.spacing.md },
        spacing = theme.spacing.sm,
        radius = theme.radius.md,
        accessible_name = name,
        hover = hovered,
        background = computed({ open, hovered }, function(on, hot)
            return on and theme.ACCENT_LIGHT or hot and theme.FILL_HOVER or rest
        end),
        animate = { background = theme.motion.hover },
        on_click = util.on_left(function() ui.toggle_view(view) end),
        children = children(function(colour)
            return computed({ open, colour }, function(on, own) return on and theme.ACCENT or own end)
        end),
    }
end

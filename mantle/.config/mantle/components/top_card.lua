-- A card that comes by itself at the top of the screen, above every window, and never takes the keyboard.
local theme = require("config.theme")
local util = require("lib.util")
local panel_card = require("components.panel_card")

---@param opts { id: string, shown: Signal<boolean>, children: Node[]|Bound, hover?: Signal<boolean>, output?: string, leaving?: { signal: Signal<boolean>, ms: integer } } `leaving` draws the time left as a line at the foot, full again while its signal is false.
return function(opts)
    local leaving = opts.leaving
    local line = leaving and rect {
        width = "fill",
        height = theme.border_width * 2,
        align_v = "end",
        margin = { left = theme.radius.lg, right = theme.radius.lg },
        hittable = false,
        opacity = util.choose(opts.shown, 1, 0),
        animate = { opacity = theme.animation_ms },
        children = { rect {
            width = util.choose(leaving.signal, "0%", "100%"),
            height = "fill",
            radius = theme.border_width,
            background = theme.with_opacity(theme.FG, theme.opacity.disabled),
            animate = { width = {
                duration = util.choose(leaving.signal, leaving.ms, theme.animation_ms), easing = "linear", from = "100%",
            } },
        } },
    }
    return panel {
        id = opts.id,
        namespace = "mantle-" .. opts.id:gsub("_", "-"),
        output = opts.output,
        layer = "overlay",
        anchor = { top = true },
        margin = { top = theme.spacing.lg },
        visible = util.linger(opts.shown, theme.animation_ms),
        child = rect { hover = opts.hover, children = { panel_card(opts.children, {
            width = theme.tile_width * 4,
            tone = "dialog",
            opacity = util.choose(opts.shown, 1, 0),
            animate = { opacity = { duration = theme.animation_ms, from = 0 } },
        }), line } },
    }
end

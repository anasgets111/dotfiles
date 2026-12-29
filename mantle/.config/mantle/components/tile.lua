-- A square button: its picture over its word.
local theme = require("config.theme")
local util = require("lib.util")
local cell = require("components.cell")
local glyph = require("components.glyph")

---@class TileOpts
---@field slot string A `hover` slot unique to this tile.
---@field icon? string|Bound A `config/icons.lua` glyph.
---@field picture? Node Drawn in place of `icon`, such as an app's own icon.
---@field label string|Bound
---@field on_activate fun()
---@field selected? Signal<boolean>
---@field disabled? Signal<boolean>
---@field visible? boolean|Bound
---@field width? Length Default "fill", an equal share of its row.
---@field size? "tall"|"side"|"plain"|"slim" "tall" is 110 px with a 16 px word, "side" 72 px with the word beside the picture, "plain" 72 px with a word in body text, "slim" one line of a row's height for a long name. Default 72 px with a small word.

---@param opts TileOpts
return function(opts)
    local hovered = hover(opts.slot)
    local tall, side = opts.size == "tall", opts.size == "side"
    local big = tall or side
    local slim = opts.size == "slim"
    local plain = opts.size == "plain" or slim
    local ink = util.choose(opts.selected or false, theme.ACCENT, theme.FG)
    local picture = opts.picture or glyph(opts.icon, ink, tall and theme.icon.xl or theme.icon.lg, { align = "center" })
    if side or slim then picture.align_v = "center" else picture.align_h = "center" end
    return ((side or slim) and row or column) {
        width = opts.width or "fill",
        height = slim and theme.control.lg or tall and theme.tile_tall or theme.tile_height,
        align_h = "center",
        align_v = "center",
        padding = { left = slim and theme.spacing.md or theme.spacing.xs, right = slim and theme.spacing.md or theme.spacing.xs },
        spacing = big and theme.spacing.md or theme.spacing.sm,
        radius = theme.radius.md,
        visible = opts.visible,
        opacity = opts.disabled and util.choose(opts.disabled, theme.opacity.disabled, 1),
        hover = hovered,
        background = util.tint(opts.selected or false, hovered)(theme.ACCENT_LIGHT, theme.ACCENT_LIGHT, theme.FILL_HOVER, theme.FILL),
        animate = { background = theme.motion.hover },
        on_click = util.on_left(function()
            if not (opts.disabled and opts.disabled:get()) then opts.on_activate() end
        end),
        children = { picture, cell(opts.label, ink, big and theme.font.md or plain and theme.font.sm or theme.font.xs, {
            bold = not plain, width = slim and "fill" or nil, align = not slim and "center" or nil, align_v = (side or slim) and "center" or nil,
        }) },
    }
end

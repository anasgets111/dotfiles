-- `cell` in `theme.symbol_font`, with `cell`'s signature, for a `config/icons.lua` glyph. Outline
-- unless `opts.font_variations` says otherwise.
local cell = require("components.cell")
local theme = require("config.theme")
local util = require("lib.util")

---@param content string|Bound
---@param color? Color|Bound
---@param size? integer
---@param opts? { width?: integer|"fill", align?: "start"|"center"|"end", align_v?: "start"|"center"|"end", visible?: boolean|Bound, wrap?: "none"|"word"|Bound, max_lines?: integer|Bound, on_link?: fun(href: string), font_variations?: table<string, number>|Bound, animate?: TextAnimations|Bound }
return function(content, color, size, opts)
    opts = util.with(opts, "font", theme.symbol_font)
    opts.font_variations = opts.font_variations or theme.symbol_axes.outline
    opts.line_height = 1
    return cell(content, color, size, opts)
end

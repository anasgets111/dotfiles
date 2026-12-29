-- `text` with the shell's defaults. `elide = "end"` cuts only a bounded `opts.width`, because
-- "WWWWW" and "iiiii" differ in width and a character count is the wrong unit. `opts.wrap` moves the
-- ellipsis to the last of `opts.max_lines`. It is off by default, since a second line grows bar slots.
-- `opts.align` sets `text_align` inside the cell and `align_h` for a content-sized box in a stacking
-- parent or `column`; `row` ignores `align_h`. `text_align` alone leaves the box at x=0.
local theme = require("config.theme")
local util = require("lib.util")

-- The last typed hop before `text.content`. A `list` `each` is `fun(item: any)`, so a raw span array
-- could reach `content` and freeze the shell on its last good scene. Image spans are not text, and
-- `notifications.notification_body` converts them.
-- Small text breathes, a big number sits tight. Inter's `opsz` axis swaps in its display shapes from 20 px.
local function leading(size)
    return size >= theme.font.xxl and 1.1 or size >= theme.font.xl and 1.2 or size >= theme.font.lg and 1.3 or 1.375
end
local DISPLAY = { opsz = 32 }

---@param content string|TextRun[]|Bound
---@param color? Color|Bound
---@param size? integer
---@param opts? { bold?: boolean|Bound, width?: integer|"fill", max_width?: integer, align?: "start"|"center"|"end", align_v?: "start"|"center"|"end", visible?: boolean|Bound, wrap?: "none"|"word"|Bound, max_lines?: integer|Bound, elided?: Bound, on_link?: fun(href: string), font?: string|Bound, line_height?: number, font_variations?: table<string, number>|Bound, animate?: TextAnimations|Bound }
return function(content, color, size, opts)
    opts = opts or {}
    size = size or theme.font.sm
    -- A size that is a signal keeps body text's shape.
    local shape = type(size) == "number" and size or theme.font.sm
    return text {
        content = content,
        foreground = color or theme.FG,
        font_size = size,
        line_height = opts.line_height or leading(shape),
        letter_spacing = shape >= theme.font.xl and -0.02 * shape or nil,
        font = opts.font,
        font_variations = opts.font_variations or shape >= theme.font.lg and DISPLAY or nil,
        font_weight = opts.bold ~= nil and util.choose(opts.bold, theme.weight, 400) or nil,
        width = opts.width,
        max_width = opts.max_width,
        align_v = opts.align_v,
        align_h = opts.align,
        visible = opts.visible,
        text_align = opts.align,
        elide = "end",
        elided = opts.elided,
        wrap = opts.wrap,
        max_lines = opts.max_lines,
        on_link = opts.on_link,
        animate = opts.animate,
    }
end

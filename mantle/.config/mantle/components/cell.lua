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
---@param content string|TextRun[]|Bound
---@param color? Color|Bound
---@param size? integer
---@param opts? { bold?: boolean|Bound, width?: integer|"fill", max_width?: integer, align?: "start"|"center"|"end", align_v?: "start"|"center"|"end", visible?: boolean|Bound, wrap?: "none"|"word"|Bound, max_lines?: integer|Bound, elided?: Bound, on_link?: fun(href: string), font?: string|Bound, font_variations?: table<string, number>|Bound, letter_spacing?: number|Bound, animate?: TextAnimations|Bound }
return function(content, color, size, opts)
    opts = opts or {}
    return text {
        content = content,
        foreground = color or theme.FG,
        font_size = size or theme.font.md,
        font = opts.font,
        font_variations = opts.font_variations,
        font_weight = opts.bold ~= nil and util.choose(opts.bold, 700, 400) or nil,
        letter_spacing = opts.letter_spacing,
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

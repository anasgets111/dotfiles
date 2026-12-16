-- A glyph and a line of text on a tinted ground: an error, a hold, or a note standing in for content.
local theme = require("config.theme")
local cell = require("components.cell")
local glyph = require("components.glyph")
local util = require("lib.util")

local TONES = {
    error = { theme.RED, theme.with_opacity(theme.RED, theme.opacity.subtle) },
    active = { theme.ACCENT, theme.ACCENT_SUBTLE },
    neutral = { theme.DIM, theme.GLASS_CONTENT },
}

---@param codepoint string|Bound
---@param content string|Bound
---@param opts? { tone?: "error"|"active"|"neutral", height?: integer, radius?: integer, visible?: boolean|Bound, trailing?: table } `visible` defaults to non-empty `content`.
return function(codepoint, content, opts)
    opts = opts or {}
    local ink, ground = table.unpack(TONES[opts.tone or "error"])
    local visible = opts.visible
    if visible == nil then
        visible = util.lift(content, function(text) return (text or "") ~= "" end)
    end
    return row {
        width = "fill",
        height = opts.height,
        align_v = "center",
        spacing = theme.spacing.sm,
        padding = { left = theme.spacing.md, right = theme.spacing.sm, top = theme.spacing.xs, bottom = theme.spacing.xs },
        radius = opts.radius or theme.radius.sm,
        background = ground,
        visible = visible,
        children = {
            glyph(codepoint, ink, theme.icon.sm, { align_v = "center" }),
            cell(content, ink, theme.font.sm, { width = "fill", align_v = "center", wrap = "word", max_lines = 2 }),
            opts.trailing,
        },
    }
end

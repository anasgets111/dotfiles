-- A warning glyph and a line of text on a tinted ground: an error, or a neutral note.
local theme = require("config.theme")
local icons = require("config.icons")
local cell = require("components.cell")
local glyph = require("components.glyph")
local panel_action_icon = require("components.panel_action_icon")
local util = require("lib.util")

local TONES = {
    error = { theme.RED, theme.RED_FILL },
    neutral = { theme.DIM, theme.FILL },
}

---@param content string|Bound
---@param opts? { tone?: "error"|"neutral", visible?: boolean|Bound, on_dismiss?: fun(), slot?: string, bottom?: integer } `visible` defaults to non-empty `content`; `on_dismiss` adds a cross and needs `slot`.
return function(content, opts)
    opts = opts or {}
    local ink, ground = table.unpack(TONES[opts.tone or "error"])
    local visible = opts.visible
    if visible == nil then
        visible = util.lift(content, function(text) return (text or "") ~= "" end)
    end
    local cross = opts.on_dismiss and
        panel_action_icon(icons.close, opts.on_dismiss, { slot = opts.slot, tint = theme.RED })
    -- Its ground stands as near the top and bottom as the side.
    if cross then
        cross.margin = {
            top = theme.spacing.xs - theme.spacing.sm,
            bottom = theme.spacing.xs -
                theme.spacing.sm
        }
    end
    return row {
        width = "fill",
        -- As tall as the cross makes it, with or without one.
        min_height = theme.control.sm + 2 * theme.spacing.xs,
        margin = { bottom = opts.bottom or 0 },
        align_v = "center",
        spacing = theme.spacing.sm,
        padding = { left = theme.spacing.md, right = opts.on_dismiss and theme.spacing.xs or theme.spacing.md, top = theme.spacing.sm, bottom = theme.spacing.sm },
        radius = theme.radius.md,
        background = ground,
        visible = visible,
        children = {
            glyph(icons.warning, ink, theme.icon.sm, { align_v = "center" }),
            cell(content, ink, theme.font.sm, { width = "fill", align_v = "center", wrap = "word", max_lines = 2 }),
            cross,
        },
    }
end

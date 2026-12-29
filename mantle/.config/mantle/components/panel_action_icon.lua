-- A bare glyph that gains a ground under the pointer. Active modes keep an accent glyph and ground.
local theme = require("config.theme")
local util = require("lib.util")
local icon_button = require("components.icon_button")

---@param glyph string|Bound A `text` glyph, or a signal of one for a control whose icon follows state.
---@param on_activate fun()?
---@param opts { slot: string, tint?: Color|Bound, visible?: boolean|Bound, size?: "xs"|"sm"|"md"|integer, icon_size?: integer, disabled?: Signal, spinning?: Signal, active?: Signal }
return function(glyph, on_activate, opts)
    local tint = opts.tint or theme.FG
    local step = opts.size or "sm"
    -- The same slot as `icon_button`'s, so the glyph brightens with the button's hover.
    local hovered = hover(opts.slot)
    local active = opts.active
    local foreground = computed({ hovered, active or false, tint }, function(is_hovered, is_active, color)
        return is_active and theme.ACCENT
            or is_hovered and color or theme.DIM
    end)

    return icon_button(glyph, on_activate, {
        slot = opts.slot,
        size = type(step) == "number" and step or theme.control[step],
        -- `icon_size` evens out a glyph that draws optically larger than its neighbours.
        icon_size = opts.icon_size or theme.icon.md,
        radius = theme.radius.sm,
        background = util.choose(active, theme.ACCENT_LIGHT, theme.CLEAR),
        foreground = foreground,
        visible = opts.visible,
        spinning = opts.spinning,
        disabled = opts.disabled,
    })
end

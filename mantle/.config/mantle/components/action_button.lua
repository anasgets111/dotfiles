-- A labelled button, for when the word is the point: "Update", "Retry", "Close". `opts.icon` is the
-- theme icon a sender's `action-icons` key names, beside the label or alone without one.
local util = require("lib.util")
local theme = require("config.theme")
local cell = require("components.cell")
local glyph = require("components.glyph")
local spinner = require("components.spinner")

-- `solid` and `danger` are the only opaque grounds and pick their own ink. The other tints show panel
-- glass through the label.
local function opaque(colour, lifted)
    return { rest = colour, hover = lifted, border = colour, text = theme.text_contrast(colour) }
end

local function ink(colour, lifted)
    return {
        rest = theme.CLEAR,
        hover = lifted,
        border = theme.CLEAR,
        text = colour,
        size = theme.font.xs,
        pad = theme.spacing.sm,
    }
end

local GROUND = {
    accent = { rest = theme.ACCENT_SUBTLE, hover = theme.ACCENT_LIGHT, border = theme.ACCENT_MEDIUM },
    quiet = { rest = theme.GLASS_CONTROL, hover = theme.GLASS_CONTROL_HOVER, border = theme.GLASS_BORDER },
    subtle = { rest = theme.GLASS_CONTROL_SUBTLE, hover = theme.GLASS_CONTROL_HOVER, border = theme.BORDER_SUBTLE },
    solid = opaque(theme.ACCENT, theme.ACCENT_HOVER),
    -- The recorder's Stop, the one action that ends something already running.
    danger = opaque(theme.RED, theme.RED_HOVER),
    -- Ink alone, a ground only under the pointer: the small actions that close a card's details.
    text = ink(theme.DIM, theme.GLASS_HOVER),
    text_danger = ink(theme.RED, theme.with_opacity(theme.RED, theme.opacity.subtle)),
}

---@param label string|Bound
---@param on_activate? fun() Absent on a `submits_secure` button, whose click is the field's Enter.
---@param slot string A `hover` slot unique to this button; two buttons sharing one light up together.
---@param opts? { icon?: string, glyph?: string|Bound, tone?: "accent"|"quiet"|"subtle"|"solid"|"danger"|"text"|"text_danger", width?: integer|"fill", height?: integer, font_size?: integer, max_lines?: integer, visible?: boolean|Bound, disabled?: Signal, spinning?: boolean|Signal, submits_secure?: boolean|Bound }
return function(label, on_activate, slot, opts)
    opts = opts or {}
    local ground = GROUND[opts.tone or "accent"]
    local foreground = ground.text or theme.FG
    local hovered = hover(slot)
    local height = opts.height or theme.control.md
    -- A tall button's glyph grows with it, so it keeps its weight beside the bold label.
    local glyph_size = height >= theme.control.lg and theme.icon.md or theme.icon.sm
    local children = {}
    if opts.icon then
        children[#children + 1] = icon {
            name = opts.icon,
            size = theme.icon.sm,
            align_v = "center",
            foreground = foreground,
        }
    end
    -- A config/icons.lua glyph in the same slot, a `text` node, so it takes the button's ink.
    if opts.glyph then
        local glyph_visible
        if opts.spinning ~= nil then
            glyph_visible = util.lift(opts.spinning, function(on) return not on end)
        end
        children[#children + 1] = glyph(opts.glyph, foreground, glyph_size, {
            align_v = "center",
            visible = glyph_visible,
        })
    end
    if opts.spinning then
        children[#children + 1] = spinner(opts.spinning, glyph_size, foreground)
    end
    if label and label ~= "" then
        -- Bold whether the label is a string or a signal of one; styled runs pass through.
        local label_content = util.lift(label, function(shown)
            return type(shown) == "string" and { { text = shown, bold = true } } or shown
        end)
        children[#children + 1] = cell(label_content, foreground, opts.font_size or ground.size or theme.font.sm, {
            -- Only wrapping needs the width; otherwise the row centres glyph and label together.
            width = opts.width and opts.max_lines and "fill" or nil,
            align = "center",
            align_v = "center",
            wrap = opts.max_lines and "word" or nil,
            max_lines = opts.max_lines,
        })
    end
    return row {
        submits_secure = opts.submits_secure,
        width = opts.width,
        height = not opts.max_lines and height or nil,
        min_height = opts.max_lines and height or nil,
        align_v = opts.max_lines and "stretch" or "center",
        radius = theme.radius.md,
        visible = opts.visible,
        -- Dims and ignores clicks, keeping the button's place in the row.
        opacity = opts.disabled and util.choose(opts.disabled, theme.opacity.disabled, 1),
        hover = hovered,
        background = util.choose(hovered, ground.hover, ground.rest),
        border_width = theme.border_width,
        border_color = ground.border,
        padding = {
            left = ground.pad or theme.spacing.md,
            right = ground.pad or theme.spacing.md,
            top = opts.max_lines and theme.spacing.sm or nil,
            bottom = opts.max_lines and theme.spacing.sm or nil,
        },
        animate = { background = theme.animation_ms },
        on_click = function(_, mouse_button)
            local spinning = opts.spinning and
                (type(opts.spinning) == "userdata" and opts.spinning:get() or opts.spinning == true)
            if mouse_button == "left" and on_activate and not spinning and not (opts.disabled and opts.disabled:get()) then
                on_activate()
            end
        end,
        align_h = "center",
        spacing = theme.spacing.xs,
        children = children,
    }
end

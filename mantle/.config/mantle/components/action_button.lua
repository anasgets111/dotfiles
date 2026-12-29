-- A labelled button, for when the word is the point: "Update", "Retry", "Close". `opts.icon` is the
-- theme icon a sender's `action-icons` key names, beside the label or alone without one.
local util = require("lib.util")
local theme = require("config.theme")
local cell = require("components.cell")
local glyph = require("components.glyph")
local spinner = require("components.spinner")

local TONES = {
    plain = { rest = theme.FILL, hover = theme.FILL_HOVER, ink = theme.FG },
    -- The one thing a panel or a form is for. Its own ink: the only opaque ground.
    main = { rest = theme.ACCENT, hover = theme.ACCENT_HOVER, ink = theme.text_contrast(theme.ACCENT, theme.BG, theme.FG), bold = true },
    selected = { rest = theme.ACCENT_LIGHT, hover = theme.ACCENT_LIGHT, ink = theme.ACCENT, bold = true },
    -- Ends something running, or cannot be taken back.
    danger = { rest = theme.RED_FILL, hover = theme.with_opacity(theme.RED, 0.36), ink = theme.RED, bold = true },
    -- A ground only under the pointer.
    text = { rest = theme.CLEAR, hover = theme.FILL_HOVER, ink = theme.DIM },
    text_danger = { rest = theme.CLEAR, hover = theme.RED_FILL, ink = theme.RED },
}

---@param label? string|Bound
---@param on_activate? fun() Absent on a `submits_secure` button, whose click is the field's Enter.
---@param slot string A `hover` slot unique to this button; two buttons sharing one light up together.
---@param opts? { icon?: string, glyph?: string|Bound, glyph_after?: string|Bound, filled?: boolean, tone?: "plain"|"main"|"selected"|"danger"|"text"|"text_danger", size?: "small", width?: integer|"fill", height?: integer, max_lines?: integer, label_width?: integer, visible?: boolean|Bound, disabled?: Signal, spinning?: Signal, submits_secure?: boolean|Bound, confirm?: string } `small` is 26 px, for a row. `glyph_after` follows the words, such as a fold's chevron. `label_width` caps a label beside a glyph in a button that fills. `confirm` is the question a first click asks in the button's place, in red; the second click acts and leaving takes it back.
return function(label, on_activate, slot, opts)
    opts = opts or {}
    local small = opts.size == "small"
    local hovered = hover(slot)
    local asked = opts.confirm and state(slot .. "-asked", false)
    local resting = TONES[opts.tone or "plain"]
    -- One property of the tone on show.
    ---@return any
    local function look(name)
        return asked and util.choose(asked, TONES.danger[name], resting[name]) or resting[name]
    end
    local foreground = look("ink")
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
        children[#children + 1] = glyph(opts.glyph, foreground, theme.icon.sm, {
            align_v = "center",
            font_variations = opts.filled and theme.symbol_axes.filled or nil,
            visible = util.choose(asked or opts.spinning, false, true),
        })
    end
    if opts.spinning then
        children[#children + 1] = spinner(opts.spinning, theme.icon.sm, foreground)
    end
    local words = label ~= "" and label or nil
    if asked then
        words = computed({ asked, label or "" }, function(asking, text) return asking and opts.confirm or text end)
    end
    if words then
        children[#children + 1] = cell(words, foreground, small and theme.font.xs or theme.font.sm, {
            bold = small or look("bold") or false,
            -- Alone, a long label ends in dots at the button's edge. Beside a glyph it keeps its own width, so the
            -- row centres the two together, and `label_width` is what cuts it.
            width = opts.width and (opts.max_lines or #children == 0) and "fill" or nil,
            max_width = opts.label_width,
            align = "center",
            align_v = "center",
            wrap = opts.max_lines and "word" or nil,
            max_lines = opts.max_lines,
            visible = asked and not label and asked or nil,
        })
    end
    if opts.glyph_after then
        children[#children + 1] = glyph(opts.glyph_after, foreground, theme.icon.sm, { align_v = "center" })
    end
    local height = opts.height or small and theme.control.sm or theme.control.md
    -- One line makes a wrapping button as tall as any other.
    local above = opts.max_lines and
        (height - theme.line_height(small and theme.font.xs or theme.font.sm)) / 2 or nil
    local pad = small and (label and theme.spacing.sm or theme.spacing.xs) or theme.spacing.md
    return row {
        submits_secure = opts.submits_secure,
        width = opts.width,
        height = not opts.max_lines and height or nil,
        min_height = opts.max_lines and height or nil,
        align_v = opts.max_lines and "stretch" or "center",
        radius = small and theme.radius.sm or theme.radius.md,
        visible = opts.visible,
        -- Dims and ignores clicks, keeping the button's place in the row.
        opacity = opts.disabled and util.choose(opts.disabled, theme.opacity.disabled, 1),
        hover = hovered,
        on_hover = asked and function(inside) if not inside then asked:set(false) end end or nil,
        background = computed({ hovered, look("hover"), look("rest") }, function(hot, lit, plain)
            return hot and lit or plain
        end),
        padding = {
            left = pad,
            right = pad,
            top = above,
            bottom = above,
        },
        animate = { background = theme.motion.hover },
        on_click = function(_, mouse_button)
            if mouse_button ~= "left" or not on_activate or opts.spinning and opts.spinning:get()
                or opts.disabled and opts.disabled:get() then
                return
            end
            util.clicked()
            if asked and not asked:get() then
                asked:set(true)
                return
            end
            if asked then asked:set(false) end
            on_activate()
        end,
        align_h = "center",
        spacing = theme.spacing.sm,
        children = children,
    }
end

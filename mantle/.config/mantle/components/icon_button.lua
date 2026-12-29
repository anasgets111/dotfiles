local theme = require("config.theme")
local util = require("lib.util")
local spinner = require("components.spinner")
local swap = require("components.swap")

local function PRESS(run)
    return { duration = theme.animation_fast_ms, easing = "out_quad", run = run, keyframes = { 1, 0.88, 1 } }
end

-- Open while a press plays. By slot, not per call: a click that rebuilds its own row would start a
-- fresh, closed one.
local pulses = {}

---@param glyph string|Bound A `config/icons.lua` glyph, or a signal of one.
---@param on_activate fun()?
---@param opts { slot: string, background: Color|Bound, background_hover?: Color|Bound, foreground?: Color|Bound, size?: integer, icon_size?: integer, radius?: integer, filled?: boolean, disabled?: Signal, spinning?: Signal, visible?: boolean|Bound, cursor?: any, accessible_name?: string|Bound, on_buttons?: table }
return function(glyph, on_activate, opts)
    local side = opts.size or theme.item_height
    local icon_size = opts.icon_size or theme.icon.md
    local base = opts.background
    -- A custom ground lifts on hover by default, so a coloured state survives the pointer.
    local base_hover = opts.background_hover or util.lift(base, theme.hover)
    local hovered = hover(opts.slot)
    local presses = state(opts.slot .. "-presses", 0)
    pulses[opts.slot] = pulses[opts.slot] or pulse(presses, theme.animation_fast_ms * 2)

    local ground = computed({ hovered, base, base_hover }, function(is_hovered, plain, lit)
        return is_hovered and lit or plain
    end)
    local foreground = opts.foreground or util.lift(ground, function(plain)
        return theme.text_contrast(plain, theme.BG, theme.FG)
    end)

    local function glyph_text(content)
        return text {
            content = content,
            font = theme.symbol_font,
            font_variations = opts.filled and theme.symbol_axes.filled or theme.symbol_axes.outline,
            foreground = foreground,
            font_size = icon_size,
            animate = { foreground = theme.animation_ms },
            align_h = "center",
            align_v = "center",
        }
    end
    -- A glyph that follows state crossfades between pictures.
    local face = type(glyph) == "string" and glyph_text(glyph)
        or swap(glyph, glyph_text, { width = side, height = side })
    if opts.spinning then
        face.visible = util.choose(opts.spinning, false, true)
        face = rect {
            width = side,
            height = side,
            children = { face, spinner(opts.spinning, icon_size, foreground) },
        }
    end

    -- The press dips this face, not the hit target: hit-testing follows the painted box, so a
    -- shrinking target loses a quick release near a wide pill's edge.
    local face_node = row {
        width = "fill",
        height = "fill",
        align_h = "center",
        align_v = "center",
        radius = opts.radius or side / 2,
        background = ground,
        -- Dims and ignores clicks, keeping the button's place in the row.
        opacity = opts.disabled and util.choose(opts.disabled, theme.opacity.disabled, 1) or nil,
        scale = 1,
        -- `presses` outlives the node, and a new node plays any keyframes it is given.
        animate = computed({ presses, pulses[opts.slot] }, function(count, playing)
            return {
                background = theme.animation_ms,
                opacity = theme.animation_ms,
                scale = playing and PRESS(count) or nil,
            }
        end),
        children = { face },
    }

    local node = {
        width = side,
        height = side,
        align_h = "center",
        align_v = "center",
        -- Also makes the button keyboard focusable, with Enter and Space as a left click.
        accessible_name = opts.accessible_name,
        cursor = opts.cursor,
        hover = hovered,
        visible = opts.visible,
        children = { face_node },
    }

    -- `on_activate` is the left button alone; `on_buttons` names a handler per button.
    local handlers = opts.on_buttons or on_activate and {
        left = function(_)
            if not (opts.spinning and opts.spinning:get()) and not (opts.disabled and opts.disabled:get()) then
                on_activate()
            end
        end,
    }
    if handlers then
        -- Any button dips under the press, so a click is felt before whatever it opens.
        node.on_press = function()
            presses:set(presses:get() + 1)
        end
        node.on_click = function(rect, mouse_button)
            local handler = handlers[mouse_button]
            if handler then handler(rect) end
        end
    end

    return row(node)
end

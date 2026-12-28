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

return function(glyph, on_activate, opts)
    -- `flat` is an item inside a bar capsule: no ground of its own until hovered, and no ring unless
    -- selected, since the capsule draws both.
    local flat = opts.flat
    local side = opts.size or flat and theme.control.sm or theme.item_height
    local rest = flat and theme.CLEAR or theme.GLASS_CONTROL
    local icon_size = opts.icon_size or theme.icon.md
    local idle_visible = util.choose(opts.spinning, false, true)
    -- `state` is the bar's one language for a glyph: "off" dims its outline, "on" fills it, "override"
    -- fills it too, on the `background` its caller colours for a control that changed what the system
    -- does. Without it a glyph stays outlined.
    local mode = opts.state
    local base = opts.background or rest
    -- A custom ground lifts on hover by default, so a coloured state survives the pointer.
    local base_hover = opts.background_hover or util.lift(base, theme.hover)
    local hovered = hover(opts.slot)
    local presses = state(opts.slot .. "-presses", 0)
    pulses[opts.slot] = pulses[opts.slot] or pulse(presses, theme.animation_fast_ms * 2)

    local ground = computed({ hovered, base, base_hover }, function(is_hovered, plain, lit)
        return is_hovered and lit or plain
    end)

    -- "off" is solid `DIM`: the bar sits on the wallpaper, so a see-through ink loses contrast on a
    -- bright one. The pointer lifts it to full ink.
    local foreground = opts.foreground or
        computed({ mode or "on", ground, hovered }, function(current, plain, is_hovered)
            return current == "off" and not is_hovered and theme.DIM or
                theme.text_contrast(plain)
        end)

    -- Selection wins the ring; otherwise it follows the pointer.
    local border_color = opts.border_color
    if opts.border ~= false and border_color == nil then
        border_color = computed({ opts.selected or hovered, hovered }, function(is_selected, is_hovered)
            if opts.selected and is_selected then
                return theme.ACCENT
            end
            if flat then
                return theme.CLEAR
            end
            return is_hovered and theme.GLASS_BORDER_HOVER or theme.GLASS_BORDER
        end)
    end

    -- `opts.art` is a themed name or path drawn in place of the glyph. `PaintStyle::Icon` takes no
    -- tint, so artwork and a tintable glyph are two nodes, not one property. An empty name falls back to the glyph, so a workspace draws its
    -- window's icon or its number from one button.
    local axes = mode and util.lift(mode, function(current)
        return current == "off" and theme.symbol_axes.outline or theme.symbol_axes.filled
    end) or theme.symbol_axes.outline
    local function face(art)
        if art == nil or art == "" then
            -- A `config/icons.lua` glyph is one private-use codepoint; anything else is text, such as
            -- a workspace number or a layout code, in the text font.
            local function glyph_text(content)
                local code = type(content) == "string" and utf8.len(content) == 1 and utf8.codepoint(content)
                local symbol = code and code >= 0xE000 and code <= 0xF8FF
                return text {
                    content = content,
                    font = symbol and theme.symbol_font or nil,
                    font_variations = symbol and axes or nil,
                    foreground = foreground,
                    font_size = icon_size,
                    animate = { foreground = theme.animation_ms },
                    align_h = "center",
                    align_v = "center",
                }
            end
            -- A glyph that follows state crossfades between pictures.
            local idle_glyph = type(glyph) == "string" and glyph_text(glyph)
                or swap(glyph, glyph_text, { width = side, height = side })
            idle_glyph.visible = idle_visible
            if opts.spinning == nil then
                return idle_glyph
            end
            return rect {
                width = side,
                height = side,
                children = { idle_glyph, spinner(opts.spinning, icon_size, foreground) },
            }
        end
        return icon {
            name = art,
            size = theme.icon.md,
            align_h = "center",
            align_v = "center",
        }
    end

    local badge_node = opts.badge and text {
        content = opts.badge,
        foreground = foreground,
        font = theme.symbol_font,
        font_variations = theme.symbol_axes.outline,
        font_size = theme.band_font_size,
        align_h = "end",
        align_v = "end",
        translate = { x = -theme.spacing.xs, y = -theme.spacing.xs },
        animate = { foreground = theme.animation_ms },
    }

    -- `content` is a caller's node in place of the glyph, sized by what it holds.
    local width = opts.content == nil and side or nil
    -- The press dips this face, not the hit target: hit-testing follows the painted box, so a
    -- shrinking target loses a quick release near a wide pill's edge.
    -- Filling, so a caller that stretches or narrows the button (`expanding_pill.cell`) moves the face too.
    local face_node = row {
        width = width and "fill",
        height = "fill",
        align_h = "center",
        align_v = "center",
        radius = opts.radius or side / 2,
        background = ground,
        -- Dims and ignores clicks, keeping the button's place in the row.
        opacity = opts.disabled and util.choose(opts.disabled, theme.opacity.disabled, 1) or opts.opacity,
        scale = 1,
        border_width = opts.border ~= false and theme.border_width or nil,
        border_color = opts.border ~= false and border_color or nil,
        -- The ground and ring ease under the pointer and on selection. A constant `opacity` never
        -- moves, so easing it costs a button that never dims nothing.
        -- `presses` outlives the node, and a new node plays any keyframes it is given.
        animate = computed({ presses, pulses[opts.slot] }, function(count, playing)
            return {
                background = theme.animation_ms,
                border_color = theme.animation_ms,
                opacity = theme.animation_ms,
                scale = playing and PRESS(count) or nil,
            }
        end),
        -- Through `children`, not two `visible` siblings: a hidden subtree stays resolved
        -- (`lua-meta/nodes.lua`).
        children = opts.content and { opts.content } or util.lift(opts.art, function(art)
            return { badge_node and rect { width = side, height = side, children = { face(art), badge_node } } or
            face(art) }
        end),
    }

    local node = {
        width = width,
        height = side,
        align_h = "center",
        align_v = "center",
        geometry = opts.geometry,
        -- Also makes the button keyboard focusable, with Enter and Space as a left click.
        accessible_name = opts.accessible_name,
        cursor = opts.cursor,
        hover = hovered,
        on_drag = opts.on_drag,
        visible = not opts.reveal and opts.visible or nil,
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
    if handlers or opts.on_drag then
        -- Any button dips under the press, so a click is felt before whatever it opens.
        node.on_press = function()
            presses:set(presses:get() + 1)
        end
    end
    if handlers then
        node.on_click = function(rect, mouse_button)
            local handler = handlers[mouse_button]
            if handler then handler(rect) end
        end
    end

    if not opts.reveal then
        return row(node)
    end
    -- `reveal` is the parent's spacing: the button grows in and out instead of popping, and a
    -- negative margin cancels its gap while it is closed.
    local shown = opts.visible
    return rect {
        width = util.choose(shown, side, 0),
        height = side,
        align_v = "center",
        clip = "box",
        margin = util.choose(shown, { right = 0 }, { right = -opts.reveal }),
        opacity = util.choose(shown, 1, 0),
        visible = util.linger(shown, theme.animation_ms),
        animate = { width = theme.animation_ms, margin = theme.animation_ms, opacity = theme.animation_ms },
        children = { row(node) },
    }
end

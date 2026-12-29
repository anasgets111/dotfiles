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

---@class IconButtonOpts
---@field slot string
---@field size? integer Default `theme.item_height`.
---@field icon_size? integer
---@field radius? integer Default a circle.
---@field background? Color|Bound Default `theme.FILL`.
---@field background_hover? Color|Bound Default `background`, lifted.
---@field foreground? Color|Bound Default what reads on the ground.
---@field selected? Signal<boolean>
---@field disabled? Signal<boolean>
---@field spinning? Signal<boolean>
---@field visible? boolean|Bound
---@field cursor? Cursor|Bound

---@param glyph string|Bound A `config/icons.lua` glyph.
---@param on_activate fun()?
---@param opts IconButtonOpts
return function(glyph, on_activate, opts)
    local side = opts.size or theme.item_height
    local icon_size = opts.icon_size or theme.icon.md
    local base = opts.background or theme.FILL
    -- A custom ground lifts on hover by default, so a coloured state survives the pointer.
    local base_hover = opts.background_hover or util.lift(base, theme.hover)
    local hovered = hover(opts.slot)
    local presses = state(opts.slot .. "-presses", 0)
    pulses[opts.slot] = pulses[opts.slot] or pulse(presses, theme.animation_fast_ms * 2)

    local ground = computed({ hovered, base, base_hover, opts.selected or false },
        function(is_hovered, plain, lit, is_selected)
            return is_selected and theme.ACCENT_MEDIUM or is_hovered and lit or plain
        end)
    local foreground = opts.foreground or ground:map(function(plain)
        return theme.text_contrast(plain, theme.BG, theme.FG)
    end)

    local function picture(content)
        return text {
            content = content,
            font = theme.symbol_font,
            font_variations = theme.symbol_axes.outline,
            foreground = foreground,
            font_size = icon_size,
            animate = { foreground = theme.animation_ms },
            align_h = "center",
            align_v = "center",
        }
    end
    -- A glyph that follows state crossfades between pictures.
    local face = type(glyph) == "string" and picture(glyph) or swap(glyph, picture, { width = side, height = side })
    face.visible = util.choose(opts.spinning, false, true)

    -- The press dips this face, not the hit target: hit-testing follows the painted box, so a
    -- shrinking target loses a quick release near its edge.
    local face_node = rect {
        width = "fill",
        height = "fill",
        radius = opts.radius or side / 2,
        background = ground,
        -- Dims and ignores clicks, keeping the button's place in the row.
        opacity = opts.disabled and util.choose(opts.disabled, theme.opacity.disabled, 1),
        scale = 1,
        -- `presses` outlives the node, and a new node plays any keyframes it is given.
        animate = computed({ presses, pulses[opts.slot] }, function(count, playing)
            return {
                background = theme.animation_ms,
                opacity = theme.animation_ms,
                scale = playing and PRESS(count) or nil,
            }
        end),
        children = { face, opts.spinning and spinner(opts.spinning, icon_size, foreground) or nil },
    }

    return row {
        width = side,
        height = side,
        align_h = "center",
        align_v = "center",
        cursor = opts.cursor,
        hover = hovered,
        visible = opts.visible,
        -- Any button dips under the press, so a click is felt before whatever it opens.
        on_press = on_activate and function() presses:set(presses:get() + 1) end,
        on_click = on_activate and util.on_left(function()
            if not (opts.spinning and opts.spinning:get()) and not (opts.disabled and opts.disabled:get()) then
                on_activate()
            end
        end),
        children = { face_node },
    }
end

-- The launcher's search pill: the web engine's own pill growing in it, the glass it shares with the mode
-- rail, and its tooltips. The launcher owns the text field and what its keys do.
local theme = require("config.theme")
local icons = require("config.icons")
local cell = require("components.cell")
local glyph = require("components.glyph")
local util = require("lib.util")
local rail = require("modules.global.launcher.rail")
local web_provider = require("modules.global.launcher.web")

local M = {}

local WEB_MS = 340
local SIZE = theme.launcher_search_height
local SEARCH_PADDING = theme.spacing.xl

-- Durations are whole milliseconds.
local function web_ms(fraction)
    return math.floor(fraction * WEB_MS + 0.5)
end

-- The web pill's press: a dip over 25% of the run and a rise over the next 37%, mirrored on exit.
local function press(rest, pressed, entering)
    return {
        duration = WEB_MS,
        keyframes = {
            rest,
            { value = rest,    duration = entering and 0 or web_ms(0.38) },
            { value = pressed, duration = web_ms(entering and 0.25 or 0.37) },
            { value = rest,    duration = web_ms(entering and 0.37 or 0.25) },
        },
    }
end

local function shadows(blur, y)
    return { { color = theme.LAUNCHER_SHADOW, blur = blur, offset = { x = 0, y = y } } }
end
M.SHADOWS = shadows(theme.launcher_shadow_blur, theme.launcher_shadow_y)
local press_runs = {}
for _, entering in ipairs({ true, false }) do
    local lift = theme.launcher_shadow_y * 0.43
    press_runs[entering] = {
        scale = press({ x = 1, y = 1 }, { x = 0.985, y = 0.945 }, entering),
        shadows = press(M.SHADOWS, shadows(theme.launcher_shadow_blur * 0.72, theme.launcher_shadow_y - lift), entering),
    }
end

local function tip(label, hovered, x)
    return rect {
        width = theme.launcher_tooltip_width,
        height = theme.control.xs,
        translate = util.lift(x, function(left)
            return { x = left, y = -theme.control.xs - theme.spacing.sm }
        end),
        opacity = util.choose(hovered, 1, 0),
        animate = { opacity = theme.animation_fast_ms },
        radius = theme.radius.md,
        background = theme.ELEVATED,
        children = { cell(label, theme.FG, theme.font.sm, { align = "center", align_v = "center" }) },
    }
end

---@param field table The text field, which fills what the glyph and the engine pill leave.
---@param mode Signal<string>
---@param choose fun(mode: string)
---@return table
function M.new(field, mode, choose)
    local web = util.is(mode, "web")
    local web_moving = pulse(web, WEB_MS)
    -- The pill's reveal runs over 36-80% of the web transition, mirrored on exit.
    local pill_motion = web:map(function(on)
        local window = { duration = web_ms(0.44), delay = web_ms(on and 0.36 or 0.2) }
        return { width = window, opacity = window, scale = window }
    end)

    local engine_label = geometry("launcher_engine_label")
    local pill_width = engine_label:map(function(box)
        return box.width + theme.spacing.md + theme.control.sm
    end)
    local return_hover = hover("launcher-return")
    local pill_close_hover = hover("launcher-pill-close")

    local search = rail.bind(row {
        height = SIZE,
        align_v = "center",
        spacing = theme.spacing.sm,
        padding = { left = SEARCH_PADDING, right = SEARCH_PADDING },
        children = {
            rect {
                hover = return_hover,
                width = theme.icon.lg,
                height = theme.icon.lg,
                align_v = "center",
                radius = theme.icon.lg / 2,
                background = util.choose(return_hover, theme.ACCENT_SUBTLE, theme.CLEAR),
                animate = { background = theme.animation_fast_ms },
                on_click = function()
                    choose("search")
                end,
                children = { glyph(icons.search, theme.DIM, theme.icon.lg, { align = "center", align_v = "center" }) },
            },
            rect {
                width = computed({ web, pill_width }, function(on, width)
                    return on and width or 0
                end),
                height = theme.control.md,
                align_v = "center",
                radius = theme.control.md / 2,
                background = theme.ACCENT_LIGHT,
                clip = "rounded",
                opacity = util.choose(web, 1, 0),
                scale = util.choose(web, 1, 0.92),
                animate = pill_motion,
                children = { row {
                    width = "fill",
                    height = "fill",
                    align_v = "center",
                    padding = { left = theme.spacing.md },
                    children = {
                        cell(web_provider.ENGINE, theme.FG, theme.font.md, { width = "fill", align_v = "center" }),
                        rect {
                            hover = pill_close_hover,
                            width = theme.control.sm,
                            height = "fill",
                            on_click = function()
                                choose("search")
                            end,
                            children = { glyph(icons.close, theme.DIM, theme.icon.sm, { align = "center", align_v = "center" }) },
                        },
                    },
                } },
            },
            field,
        },
    }, { width = rail.width })

    local layers = {
        rail.bind(rect {
            width = "fill",
            height = "fill",
            compositor_blur = true,
            -- As the glass is translucent, the shadow shows through it.
            shadow_mode = "content",
            background = theme.LAUNCHER_FILL,
            shadows = M.SHADOWS,
            effect = { shader = {
                source = mantle.config_dir .. "/shaders/launcher_sheen.frag",
                -- Room for the last circle's spring overshoot.
                padding = theme.spacing.md,
                params = {
                    fill = theme.rgba(theme.LAUNCHER_FILL),
                    sheen = theme.rgba(theme.GLASS_BORDER_HOVER),
                    shade = theme.rgba(theme.LAUNCHER_SHADOW),
                    edge_width = theme.border_width,
                    diameter = SIZE,
                },
            } },
        }, { shape = rail.shape }, computed({ web_moving, web }, function(moving, on)
            return { shadows = moving and press_runs[on].shadows or nil }
        end)),
        search,
        -- Measures the engine name for the pill, which animates a number, not a content size.
        text { content = web_provider.ENGINE, font_size = theme.font.md, geometry = engine_label, opacity = 0 },
        tip("Search", return_hover, SEARCH_PADDING + (theme.icon.lg - theme.launcher_tooltip_width) / 2),
        tip("Return to search", pill_close_hover, pill_width:map(function(width)
            return SEARCH_PADDING + theme.icon.lg + theme.spacing.sm + width
                - (theme.control.sm + theme.launcher_tooltip_width) / 2
        end)),
    }
    return rect {
        width = "fill",
        height = SIZE,
        animate = computed({ web_moving, web }, function(moving, on)
            return moving and { scale = press_runs[on].scale } or {}
        end),
        children = util.concat(layers, rail.buttons(mode, choose)),
    }
end

return M

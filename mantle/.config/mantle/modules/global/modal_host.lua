-- One surface for the dim, the outside-click catcher and every modal: a surface per modal doubled the
-- dim while cross-fading, and same-layer order is the compositor's, so a separate one ate clicks.
--
-- The launcher and Settings are pages of one glass, which grows from one to the other. Such a module returns
-- `{ kind, height, body, focus }`: `body` is the page's children, top to bottom, and `focus` the field that gets the
-- typing back after a click on the glass or a control. Optional: `id`, the same for two kinds that are one page;
-- `overlay`, children over the glass; `back`, which closes what lies over the page and says whether there was
-- something, asked before Escape or a click outside closes the window; `clear`, where the desktop is what is being
-- changed, so it is left sharp. `height` and `clear` may be signals.
-- The details of a broken config are a `components/modal.lua` card.
local theme = require("config.theme")
local util = require("lib.util")
local wallpaper = require("lib.wallpaper")
local ui_state = require("lib.ui_state")

local settings = require("modules.global.settings")
local rescue_details = require("modules.global.rescue_details")
-- Last: it collects the actions the other modules add as they load.
local launcher = require("modules.global.launcher")

-- What the smallest screen leaves: a change on the Screens page can shrink one under the tokens.
local room = mantle.screens:map(function(screens)
    local width, height = math.huge, math.huge
    for _, screen in ipairs(screens) do
        width = math.min(width, screen.width - 2 * theme.spacing.lg)
        height = math.min(height, screen.height - theme.bar_height - theme.window_top - theme.spacing.lg)
    end
    return { width = math.max(1, width), height = math.max(1, height) }
end)

local active = ui_state.active_modal
local any_modal = active:map(function(kind) return kind ~= "" end)

local FADE = theme.motion.close.duration

local windows, nodes = {}, {}
-- Only after the mouse: Enter on a control Tab reached leaves the keyboard there.
local pressed = false
---@diagnostic disable-next-line: duplicate-set-field
util.clicked = function()
    local window = windows[active:get()]
    if pressed and window then window.focus:request() end
    pressed = false
end
local width = room:map(function(most) return math.min(theme.modal_width, most.width) end)
for _, window in ipairs({ launcher.search, launcher.wallpapers, settings }) do
    local id = window.id or window.kind
    windows[window.kind] = window
    nodes[id] = nodes[id] or column {
        id = id,
        -- Its own width, centred, so a page is laid out once, not on every frame the glass follows a resized screen.
        width = width,
        height = "fill",
        align_h = "center",
        opacity = 1,
        animate = {
            opacity = { duration = theme.motion.resize.duration, from = 0 },
            exit = { duration = theme.motion.tooltip_open, opacity = 0 },
        },
        children = window.body,
    }
end

-- Mapped through the exit fade. `keyboard_interactivity` reads the same signal: `none`
-- on a still-mapped host makes Hyprland refocus the last window, onto its workspace.
local shown = util.linger(any_modal, FADE)
-- False through the first frame of an open, so the glass starts at its size.
local settled = delay(shown, 1)

local windowed = active:map(function(kind) return windows[kind] ~= nil end)
-- The page on the glass, kept while it fades out.
local page = util.hold(active:map(function(kind) return windows[kind] and kind or "" end))
local function of_page(name, fallback)
    return page:map(function(kind)
        ---@type any
        local value = windows[kind] and windows[kind][name]
        if type(value) == "userdata" then value = value:get() end
        return value == nil and fallback or value
    end)
end

-- Each open builds its page anew: a kept one would play its old exit and keep its old text.
local opening = state("modal_opening", 0)
active:on_change(function(kind, before)
    if kind ~= "" and before == "" then
        opening:set(opening:get() + 1)
    end
end)

local clear = of_page("clear", false)

local function close()
    local window = windows[active:get()]
    util.clicked()
    if not (window and window.back and window.back()) then
        ui_state.close_modal(active:get())
    end
end

local function fades(showing, from)
    return showing:map(function(open)
        local motion = open and theme.motion.open or theme.motion.close
        return { duration = motion.duration, easing = motion.easing, from = from or 0 }
    end)
end

local bare = computed({ windowed, clear }, function(on_glass, sharp) return on_glass and sharp end)
-- The picture in use or being tried, over the windows as well. The surface starts under the bar, the picture at the
-- screen's top.
local desktop = rect {
    width = "fill",
    height = "fill",
    clip = "box",
    opacity = util.choose(bare, 1, 0),
    -- To a page that blurs the desktop, it goes once the blur is on behind it, or the windows would show sharp between.
    animate = { opacity = computed({ fades(bare), bare, windowed }, function(fade, sharp, up)
        return up and not sharp and util.with(fade, "delay", theme.motion.open.duration // 2) or fade
    end) },
    children = { image {
        id = "modal_desktop",
        source = wallpaper.focused_path,
        fit = wallpaper.focused_fit,
        async = true,
        transition = wallpaper.transition,
        width = "fill",
        height = "fill",
        margin = { top = -theme.bar_height },
    } },
}

-- Still behind the glass while it goes. Made here: a delay made with the glass would not know it had been there.
local pictured = util.linger(clear, theme.motion.open.duration // 2 + FADE)

local dimmed = computed({ any_modal, bare }, function(open, sharp) return open and not sharp end)
local dim = rect {
    width = "fill",
    height = "fill",
    -- The dim fades; the blur, which the compositor draws, switches halfway through it.
    compositor_blur = true,
    background = theme.with_opacity(theme.CRUST, 0.35),
    opacity = util.choose(dimmed, 1, 0),
    animate = { opacity = fades(dimmed) },
}

local size_motion = settled:map(function(up)
    return up and { width = theme.motion.resize, height = theme.motion.resize } or {}
end)
local glass_height = computed({ of_page("height", theme.window_height), room }, function(height, most)
    return math.min(height, most.height)
end)

local function glass(instance)
    return rect {
        id = "glass-" .. instance,
        align_h = "center",
        margin = { top = theme.window_top },
        -- A press on the window's own ground would walk up to the catcher and close it.
        on_click = function() util.clicked() end,
        cursor = "default",
        geometry = geometry("modal_glass"),
        opacity = util.choose(windowed, 1, 0),
        scale = util.choose(windowed, 1, 0.98),
        animate = { opacity = fades(windowed), scale = fades(windowed, 0.98) },
        children = { rect {
            width = width,
            height = glass_height,
            animate = size_motion,
            radius = theme.radius.lg,
            clip = "rounded",
            background = theme.GLASS,
            compositor_blur = true,
            -- The compositor sees behind this surface, not the picture on it.
            effect = pictured:map(function(on) return on and { backdrop = { blur = theme.blur.card } } or {} end),
            border_width = theme.border_width,
            border_color = theme.GLASS_EDGE,
            shadows = { {
                color = theme.with_opacity(theme.CRUST, 0.6),
                blur = 2 * theme.spacing.xl,
                offset = { x = 0, y = theme.spacing.lg },
            } },
            children = page:map(function(kind)
                local window = windows[kind]
                return window and { nodes[window.id or window.kind] } or {}
            end),
        } },
    }
end

-- Only what is open or fading out is a child: a hidden card would be frozen, not dropped.
local layers = computed({
    opening, util.linger(windowed, FADE), util.linger(ui_state.modal_showing(rescue_details.kind), FADE),
}, function(instance, up, card)
    local open = {}
    if up then open[1] = glass(instance) end
    if card then open[#open + 1] = rescue_details.node end
    return open
end)

return panel {
    id = "modal_host",
    -- Escape closes the top modal when no field takes it.
    on_escape = close,
    -- One instance, on the output the compositor picks at each show.
    output = "active",
    namespace = "mantle-modal-host",
    layer = "top",
    anchor = { top = true, bottom = true, left = true, right = true },
    visible = shown,
    reset_on_close = rescue_details.reset_on_close,
    -- Released by the unmap, costing the fade's length of swallowed typing; a stray workspace
    -- switch is worse. `exclusive`, since a niri workspace switch hands an on-demand layer's keys to
    -- a window.
    keyboard_interactivity = util.choose(shown, "exclusive", "none"),
    child = rect {
        width = "fill",
        height = "fill",
        geometry = geometry("modal_host"),
        children = {
            desktop,
            dim,
            -- The catcher contains the cards rather than sitting under them: `hit::descend` stops at
            -- the first child containing the point.
            rect {
                width = "fill",
                height = "fill",
                pointer = ui_state.modal_pointer,
                cursor = "default",
                on_click = close,
                on_press = function() pressed = true end,
                children = layers,
            },
            rect { width = "fill", height = "fill", children = of_page("overlay", {}) },
        },
    },
}

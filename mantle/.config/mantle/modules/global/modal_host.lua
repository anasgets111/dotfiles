-- One surface for the dim, the outside-click catcher and every modal: a surface per modal doubled the
-- dim while cross-fading, and same-layer order is the compositor's, so a separate one ate clicks.
--
-- The launcher and Settings are pages of one glass, which grows from one to the other. Such a module returns
-- `{ kind, width, height, body, keyboard }`: `body` is the page's children, top to bottom, and `height` and
-- `keyboard` may be signals. Optional: `id`, the same for two kinds that are one page; `overlay`, children over the
-- glass; `focus`, the field that gets the typing back after a click on the glass or a control; `back`, which closes what lies over
-- the page and says whether there was something, asked before Escape or a click outside closes the window; `clear`, true (or a signal) where the desktop is what is being changed, so it is left sharp.
-- The other modals are `components/modal.lua` cards.
local theme = require("config.theme")
local util = require("lib.util")
local wallpaper = require("lib.wallpaper")
local ui_state = require("lib.ui_state")

local launcher = require("modules.global.launcher")
local settings = require("modules.global.settings")
local rescue_details = require("modules.global.rescue_details")

local modals = { launcher.search, launcher.wallpapers, settings, rescue_details }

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
-- `computed` reads a module's plain value or its signal alike.
local function read(value)
    if type(value) == "userdata" then
        return value:get()
    end
    return value
end

local windows, nodes = {}, {}
-- Only after the mouse: Enter on a control Tab reached leaves the keyboard there.
local pressed = false
---@diagnostic disable-next-line: duplicate-set-field
util.clicked = function()
    local window = windows[active:get()]
    if pressed and window and window.focus then window.focus:request() end
    pressed = false
end
-- Only cards open or fading out are children: a hidden card would be frozen, not dropped.
local cards, lingering = {}, {}
-- Scrolls only: a state reset here would miss a switch between modals, so each modal resets its
-- state with `ui_state.on_modal_close`.
local reset = {}
for _, modal in ipairs(modals) do
    if modal.body then
        local id = modal.id or modal.kind
        windows[modal.kind] = modal
        nodes[id] = nodes[id] or column {
            id = id,
            -- Its own width, centred, so the page that comes in is laid out once, not on every frame the glass grows.
            width = room:map(function(most) return math.min(modal.width, most.width) end),
            height = "fill",
            align_h = "center",
            opacity = 1,
            animate = {
                opacity = { duration = theme.motion.resize.duration, from = 0 },
                exit = { duration = theme.motion.tooltip_open, opacity = 0 },
            },
            children = modal.body,
        }
    else
        cards[#cards + 1] = modal
        lingering[#lingering + 1] = util.linger(ui_state.modal_showing(modal.kind), FADE)
        reset = util.concat(reset, modal.reset_on_close)
    end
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
        local value = windows[kind] and read(windows[kind][name])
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

local function fades(showing)
    return showing:map(function(open)
        local motion = open and theme.motion.open or theme.motion.close
        return { duration = motion.duration, easing = motion.easing, from = 0 }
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
    animate = { opacity = fades(bare) },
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
local glass_width = computed({ of_page("width", theme.modal_width), room },
    function(width, most) return math.min(width, most.width) end)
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
        animate = windowed:map(function(open)
            local motion = open and theme.motion.open or theme.motion.close
            return {
                opacity = { duration = motion.duration, easing = motion.easing, from = 0 },
                scale = { duration = motion.duration, easing = motion.easing, from = 0.98 },
            }
        end),
        children = { rect {
            width = glass_width,
            height = glass_height,
            animate = size_motion,
            radius = theme.radius.lg,
            clip = "rounded",
            background = theme.GLASS,
            compositor_blur = true,
            -- The compositor sees behind this surface, not the picture on it.
            effect = clear:map(function(on) return on and { backdrop = { blur = theme.blur.card } } or {} end),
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

local layers = computed({ opening, util.linger(windowed, FADE), table.unpack(lingering) }, function(instance, up, ...)
    local open = {}
    if up then open[1] = glass(instance) end
    for index, card in ipairs(cards) do
        if select(index, ...) then
            open[#open + 1] = card.node
        end
    end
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
    reset_on_close = reset,
    -- Released by the unmap, costing the fade's length of swallowed typing; a stray workspace
    -- switch is worse. `exclusive`, since a niri workspace switch hands an on-demand layer's keys to
    -- a window.
    keyboard_interactivity = computed({ shown, windowed, of_page("keyboard", "exclusive") }, function(up, on_glass,
                                                                                                      wanted)
        return not up and "none" or on_glass and wanted or "exclusive"
    end),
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

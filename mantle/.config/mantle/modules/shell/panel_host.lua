-- One surface and one `kind` signal for every bar panel, so mutual exclusion cannot be got wrong.
--
-- A layer surface, not a popup: the catcher handles click-outside itself, so it knows which panel
-- closed and resolves `ui_state.toggle_panel`'s ambiguity, switching panels takes one click, and no
-- grab serial is armed. The cost is the clamp below, which `constraint_adjustment` used to do.
local theme = require("config.theme")
local util = require("lib.util")
local ui_state = require("lib.ui_state")
local menu = require("components.menu")
local bar_mod = require("modules.bar")
local drag_ghost = bar_mod.drag_ghost

local network_panel = require("modules.bar.panels.network_panel")
local bluetooth_panel = require("modules.bar.panels.bluetooth_panel")
local notification_history = require("modules.bar.panels.notification_history")
local update_panel = require("modules.bar.panels.update_panel")
local audio_panel = require("modules.bar.panels.audio_panel")
local media_panel = require("modules.bar.panels.media_panel")
local screen_recorder_panel = require("modules.bar.panels.screen_recorder_panel")
local phone_panel = require("modules.bar.panels.phone_panel")
local battery_panel = require("modules.bar.panels.battery_panel")
local power_panel = require("modules.bar.panels.power_panel")

local panels = { network_panel, bluetooth_panel, notification_history, update_panel, audio_panel,
    media_panel, screen_recorder_panel, phone_panel, battery_panel, power_panel }

local by_kind = {}
local tooltips = util.concat(bar_mod.tooltips, { menu.popup })
local sections = {}
local section_rects = {}

for _, panel_item in ipairs(panels) do
    by_kind[panel_item.kind] = panel_item
    tooltips = util.concat(tooltips, panel_item.tooltips)
    local rect = geometry("panel-section-" .. panel_item.kind)
    section_rects[panel_item.kind] = rect
    sections[panel_item.kind] = column {
        id = panel_item.kind,
        width = "fill",
        spacing = panel_item.spacing or theme.spacing.md,
        geometry = rect,
        children = panel_item.body,
    }
end

for _, section in pairs(sections) do
    section.opacity = 1
    section.animate = {
        opacity = { duration = theme.motion.resize.duration, from = 0 },
        exit = { duration = theme.motion.tooltip_close // 2, opacity = 0 },
    }
end
-- In a row, which gives its child the row's own height: a content-sized parent would keep a leaving panel's room
-- and snap once it is gone. This way the glass eases to the next panel from the first frame.
local shown_section = row {
    width = "fill",
    children = { rect {
        width = "fill",
        height = "fill",
        children = ui_state.panel_kind:map(function(kind) return { sections[kind] } end),
    } },
}

local card_width = ui_state.panel_kind:map(function(kind)
    local panel = by_kind[kind]
    return (panel and panel.width) or theme.panel_width
end)

-- A panel may tint its glass, as media does with the cover's colour.
local card_glass = ui_state.panel_kind:map(function(kind)
    local panel = by_kind[kind]
    return panel and panel.glass and panel.glass:get() or theme.GLASS
end)

local CORNER = theme.spacing.xl

-- `popup_anchor` is the indicator's rect in this surface's coordinates, so centring needs no
-- translation. The hand-written clamp matters near the clock and tray, where a centred card would
-- otherwise run off the edge. It follows the screen list, so a resolution change moves the clamp; a
-- screen not listed yet clamps only at zero.
local function card_x_margin(output)
    return computed({ ui_state.popup_anchor, mantle.screens, card_width }, function(anchor, screens, width)
        local x = ((anchor and anchor.x) or 0) + ((anchor and anchor.width) or 0) / 2 - width / 2
        local screen = util.find(screens, function(item) return item.name == output end)
        if screen and screen.width then
            x = math.min(x, screen.width - width - theme.spacing.sm - CORNER)
            x = math.max(x, theme.spacing.sm + CORNER)
        end
        return { left = math.floor(math.max(0, x)) }
    end)
end

-- The card drops from behind the bar and retracts the same way, `linger` keeping it for the exit.
-- Travel is the shown section's measured height plus chrome, so a switch while closed retracts to
-- the *next* card's height; an unmeasured section falls back to the slide distance and snaps once.
-- The card is content-sized, so `animate.height` eases every switch and disclosure in place.
local CARD_PADDING = theme.spacing.lg
-- A `:get()` inside a map is tracked, so these follow the shown panel's own signal.
local card_height = ui_state.panel_kind:map(function(kind)
    local rect = section_rects[kind] and section_rects[kind]:get()
    if not rect or rect.height <= 0 then
        return nil
    end
    return rect.height + CARD_PADDING * 2
end)
-- Not offset: the bar's edge would cut the shadow that much too low. A closed card hides its reach as well.
local SHADOW = theme.spacing.xl
local hidden_top = card_height:map(function(height)
    return height and -(height + SHADOW) or -theme.panel_slide
end)
local card_margin = computed({ hidden_top, ui_state.panel_open }, function(hidden, open)
    return { top = open and 0 or hidden }
end)

-- Where the screen's edge meets the bar: a scooped box whose bottom corner point is this piece's, cut to one
-- quadrant. `+ 2` keeps the box's other scoops off the visible quadrant. Blur is a second scoop 2px wider, so the
-- region's pixel staircase then sits under the tint, not on the antialiased arc.
local function inverted_corner(corner, glass_on_right)
    local function scoop(radius, glass)
        local size = radius * 2 + 2
        return rect {
            width = size,
            height = size,
            margin = { left = glass_on_right and 0 or corner - size, top = corner - size },
            radius = radius,
            corner_shape = "scoop",
            background = glass and theme.GLASS or nil,
            compositor_blur = not glass,
        }
    end
    return rect {
        width = corner,
        height = corner,
        clip = "box",
        children = { scoop(corner, true), scoop(corner + 2, false) },
    }
end

-- The card and the scoops that join it to the bar as one outline, so its edge and shadow run round both. The top
-- lies above the box, where the bar cuts it off, so no line shows where they meet.
local ABOVE = -theme.spacing.sm
local function right(px) return { from = "right", px = px } end
local OUTLINE = {
    commands = {
        { op = "M",      points = { -CORNER, ABOVE } },
        { op = "L",      points = { right(CORNER), ABOVE } },
        { op = "L",      points = { right(CORNER), 0 } },
        { op = "corner", points = { "100%", 0 },           radius = CORNER },
        { op = "corner", points = { "100%", "100%" },      radius = theme.radius.lg },
        { op = "corner", points = { 0, "100%" },           radius = theme.radius.lg },
        { op = "corner", points = { 0, 0 },                radius = CORNER },
        { op = "L",      points = { -CORNER, 0 } },
        { op = "Z",      points = {} },
    }
}
-- The same with its scoops 2px wider, for the blur's staircase as above.
local BLUR_OUTLINE = {
    commands = {
        { op = "M",      points = { -CORNER, ABOVE } },
        { op = "L",      points = { right(CORNER), ABOVE } },
        { op = "L",      points = { right(CORNER), -2 } },
        { op = "corner", points = { right(-2), -2 },       radius = CORNER + 2 },
        { op = "L",      points = { right(-2), CORNER } },
        { op = "L",      points = { "100%", CORNER } },
        { op = "corner", points = { "100%", "100%" },      radius = theme.radius.lg },
        { op = "corner", points = { 0, "100%" },           radius = theme.radius.lg },
        { op = "L",      points = { 0, CORNER } },
        { op = "L",      points = { 2, CORNER } },
        { op = "corner", points = { 2, -2 },               radius = CORNER + 2 },
        { op = "L",      points = { -CORNER, -2 } },
        { op = "Z",      points = {} },
    }
}

-- Bar and panels share one surface: niri blurs each surface on its own, so a card on a second
-- surface met the bar at a visible seam.
local shown = util.linger(ui_state.panel_open, theme.animation_ms)

local card_animate = computed({ hidden_top, shown, ui_state.panel_open }, function(hidden, visible, open)
    local motion = open and theme.motion.open or theme.motion.close
    return visible and { margin = { duration = motion.duration, easing = motion.easing, from = { top = hidden } } } or {}
end)

-- `close_panel`, not a local handler: an outside click and a second indicator click are the same edge.
local function panel_catcher(here)
    return rect {
        width = "fill",
        height = "fill",
        cursor = "default",
        -- Not lingering: clicks reach windows while the card retracts. A peek takes none of them.
        visible = computed({ here, ui_state.panel_peek }, function(open, peek) return open and not peek end),
        on_click = ui_state.close_panel,
    }
end

local panel_body = rect {
    margin = card_margin,
    animate = card_animate,
    children = {
        rect { width = "fill", height = "fill", shape = BLUR_OUTLINE, compositor_blur = true },
        column {
            width = card_width,
            hover = hover("panel-card"),
            -- Content-sized, never `card_height`: a set height squeezes the
            -- scrolling feed, whose geometry then feeds back the cut height.
            animate = {
                width = theme.motion.resize,
                height = theme.motion.resize,
                background = theme.motion.resize,
            },
            -- Cuts the content while `height` eases, else the bottom rows paint past the glass.
            clip = "box",
            shape = OUTLINE,
            background = card_glass,
            border_width = theme.border_width,
            border_color = theme.GLASS_EDGE,
            shadows = { { color = theme.LAUNCHER_SHADOW, blur = SHADOW } },
            padding = CARD_PADDING,
            children = { shown_section },
        },
    },
}

local host = panel {
    id = "bar",
    -- Under `overlay`, so notifications and OSD still draw and click over an open panel.
    layer = "top",
    -- Three edges and a pixel zone: anchored to all four, a surface reserves nothing.
    anchor = { top = true, left = true, right = true },
    exclusive_zone = theme.bar_height,
    -- Screen-tall: Hyprland animates a layer resize by stretching the old buffer.
    height = "100%",
    -- Network asks for `"exclusive"` from the first field to the last, the waits between them included: its
    -- fields must be typable without a click, and `"none"` in a gap would hand the keyboard back. History's
    -- reply field needs only `"on_demand"`, since a click there takes the keyboard and other windows give it back.
    -- The audio sliders step on arrow keys once a click focuses one.
    -- While closed, `none` keeps focus on the active workspace.
    keyboard_interactivity = computed({
        ui_state.panel_open, ui_state.panel_kind, ui_state.panel_peek,
    }, function(open, kind, peek)
        if peek then return "none" end
        local wants = open and by_kind[kind] and by_kind[kind].keyboard
        if type(wants) == "userdata" then
            ---@cast wants Signal
            -- Tracked, as for `card_height`.
            wants = wants:get()
        end
        return wants or "none"
    end),
    -- Reaches here only from a panel that has the keyboard. Its own `on_escape` returns true to stay open.
    on_escape = function()
        local panel_item = by_kind[ui_state.panel_kind:get()]
        if not (panel_item and panel_item.on_escape and panel_item.on_escape()) then ui_state.close_panel() end
    end,
    -- Input follows drawn nodes, so a closed panel leaves only the bar and its corners clickable.
    child = function(output)
        local here = computed({ ui_state.panel_open, ui_state.panel_output }, function(open, on)
            return open and (on == "" or on == output)
        end)
        -- From `shown`: a `linger` made in here would rerun this function on each close and skip the exit.
        local shown_here = computed({ shown, ui_state.panel_output }, function(up, on)
            return up and (on == "" or on == output)
        end)
        local x_margin = card_x_margin(output)
        return rect {
            width = "fill",
            height = "fill",
            hover = hover("bar-screen-" .. output),
            on_hover = function(inside) if inside then ui_state.pointer_output:set(output) end end,
            children = {
                -- Screen-edge corners, under the catcher so a click on one closes.
                row {
                    width = "fill",
                    margin = { top = theme.bar_height },
                    children = {
                        inverted_corner(theme.radius.md, false),
                        rect { width = "fill" },
                        inverted_corner(theme.radius.md, true),
                    },
                },
                -- Starts at the bar's bottom edge, which cuts the card while it slides. Hit-testing
                -- stops at the first child holding the point, so the catcher lives in here.
                rect {
                    width = "fill",
                    height = "fill",
                    margin = { top = theme.bar_height },
                    clip = "box",
                    children = ui_state.panel_instance:map(function(instance)
                        return {
                            panel_catcher(here),
                            -- The column's margin is the horizontal placement, the row's the vertical: a
                            -- tween carries a whole edge table, so one node holding both would slide the
                            -- card sideways from the last indicator.
                            column {
                                id = "panel-" .. tostring(instance),
                                visible = shown_here,
                                margin = x_margin,
                                animate = { margin = theme.motion.resize },
                                children = { panel_body },
                            },
                        }
                    end),
                },
                -- Last, so it paints over the catcher and hit-testing reaches its indicators first.
                bar_mod.indicator(output),
                drag_ghost,
            },
        }
    end,
}

return {
    host = host,
    tooltips = tooltips,
}

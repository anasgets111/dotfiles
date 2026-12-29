local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local media = require("modules.bar.indicators.media")
local button = require("modules.bar.button")
local workspaces = require("modules.bar.indicators.workspace_strip")
local caption = require("modules.bar.indicators.active_window")
local media_panel = require("modules.bar.panels.media_panel")
local media_state = require("lib.media")
local ui_state = require("lib.ui_state")
local tooltip = require("components.tooltip")
local glyph = require("components.glyph")
local menu = require("components.menu")
local tray_menu = require("modules.bar.panels.tray_menu")

local SLOT = "media"
-- Counted from the pointer's last move, so crossing the bar never opens the panel; and long enough to reach the panel
-- from the far end of the middle.
local REST_MS = 250
local LEAVE_MS = 500

local has_track = media_state.selected:map(function(player)
    return player ~= false and player.play_state ~= "stopped"
end)

-- Hides when the opened workspace strip reaches it. Growth counts from the pass that starts an ease, not the
-- one after it, so the centre hides before the strip gets there; a shrink waits for the ease to settle.
-- Hidden, the centre keeps its last shown rect; zero wide means it is not measured yet. The strip starts at
-- the same place on every screen, so they share its rect.
local function clear_on(output)
    return computed({
        geometry("bar-center-" .. output), geometry("bar-left-" .. output), geometry("bar-right-" .. output),
        workspaces.geometry, workspaces.width,
    }, function(center, left, right, strip, target)
        local gap = theme.spacing.sm
        local growth = strip.width > 0 and math.max(0, target - strip.width) or 0
        return center.width == 0
            or (left.x + left.width + growth + gap <= center.x and center.x + center.width + gap <= right.x)
    end)
end

local hovered = hover("bar-center")
local showing = ui_state.panel_showing(media_panel.kind)

local place = button.place(SLOT, showing, clear_on)
-- The title on the screen the pointer is on: what the panel and the tooltip hang from, wherever in the middle it is.
local titled = ui_state.pointer_output:map(function(output) return place(output):get() end)

local playing = media_state.selected:map(function(player)
    return player ~= false and player.play_state == "playing"
end)

-- While a track plays, a pointer at rest anywhere in the middle opens the panel, once per visit; a click pins it.
local at = pointer("bar-center")
local armed, resting = false, nil

local function rest(on)
    if resting then resting:cancel() end
    resting = on and timer(REST_MS, function()
        resting = nil
        if armed and hovered:get() and playing:get() and not tray_menu.shown:get() then
            armed = false
            ui_state.peek_panel(media_panel.kind, titled:get())
        end
    end) or nil
end
at:map(function(point) return point and point.x .. " " .. point.y or "" end)
    :on_change(function() if armed then rest(true) end end)

local function visit(inside)
    armed = inside and playing:get()
    rest(armed)
end

local leaving
-- A slider dragged past the edge and the menu of players, which hangs over it, keep the panel.
local in_use = computed({
    hovered, hover("panel-card"), menu.is_open, state("media_seek_dragging", false), state("media_volume_dragging", false),
}, function(...)
    for _, on in ipairs({ ... }) do
        if on then return true end
    end
    return false
end)
in_use:on_change(function(used)
    if leaving then leaving:cancel() end
    leaving = not used and timer(LEAVE_MS, function()
        leaving = nil
        if ui_state.panel_peek:get() then ui_state.close_panel() end
    end) or nil
end)

-- The pill's end, wider by a note while there is a track.
local note = rect {
    width = util.choose(has_track, theme.icon.sm + theme.spacing.sm * 2, theme.spacing.sm),
    height = "fill",
    clip = "box",
    opacity = util.choose(has_track, 1, 0),
    animate = { width = theme.spring_tracking, opacity = theme.motion.hover },
    children = { glyph(icons.music_note, util.choose(playing, theme.ACCENT, theme.DIM), theme.icon.sm, {
        align = "center",
        align_v = "center",
        animate = { foreground = theme.motion.hover },
    }) },
}

-- Everything between the two sides: the visualizer, and the pointer for the title drawn over it.
local function middle(output)
    local span = computed({ geometry("bar-left-" .. output), geometry("bar-right-" .. output) }, function(left, right)
        local from = left.x + left.width
        return { x = from, width = math.max(0, right.x - from) }
    end)
    return rect {
        width = span:map(function(room) return room.width end),
        height = "fill",
        translate = span:map(function(room) return { x = room.x, y = 0 } end),
        hover = hovered,
        on_hover = visit,
        pointer = at,
        accessible_name = "Music",
        cursor = util.choose(has_track, "pointer", "default"),
        on_click = function()
            armed = false
            if has_track:get() then ui_state.toggle_panel(media_panel.kind, titled:get()) end
        end,
        children = { media },
    }
end

local function title(output)
    return row {
        geometry = geometry("bar-center-" .. output),
        height = "fill",
        visible = clear_on(output),
        hittable = false,
        children = { row {
            geometry = place(output),
            height = theme.bar_button_height,
            align_v = "center",
            padding = { left = theme.spacing.sm },
            radius = theme.bar_button_height / 2,
            background = computed({ hovered, has_track, showing }, function(hot, track, open)
                return hot and track and not open and theme.FILL_HOVER or theme.CLEAR
            end),
            animate = { background = theme.motion.hover },
            children = { caption, note },
        } },
    }
end

return {
    middle = middle,
    indicator = title,
    tooltip = tooltip {
        slot = SLOT,
        -- A playing track's panel says it.
        hovered = computed({ hovered, playing, has_track }, function(hot, plays, track)
            return hot and track and not plays
        end),
        anchor_rect = titled,
        max_width = theme.title_width,
        lines = media_state.selected:map(function(player)
            return player and { player.title ~= "" and player.title or player.identity, player.artist } or {}
        end),
    },
}

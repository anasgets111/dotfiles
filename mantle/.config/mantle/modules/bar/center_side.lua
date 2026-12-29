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
-- Long enough to cross the note on the way elsewhere, and to come back after a slip off the panel.
local REST_MS = 400
local LEAVE_MS = 300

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

local hovered = hover(SLOT)
local showing = ui_state.panel_showing(media_panel.kind)

local place = button.place(SLOT, showing, clear_on)

local playing = media_state.selected:map(function(player)
    return player ~= false and player.play_state == "playing"
end)

-- The note after the title opens the panel of a playing track once the pointer rests on it; a click anywhere here pins
-- it. From `on_hover`, since a longer title must not bring the note under a still pointer.
local noted = hover("media-note")
local resting, leaving

local function rest(inside)
    if resting then resting:cancel() end
    resting = inside and timer(REST_MS, function()
        resting = nil
        if noted:get() and playing:get() and not tray_menu.shown:get() then
            ui_state.peek_panel(media_panel.kind, hover_rect(SLOT):get())
        end
    end) or nil
end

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
    hover = noted,
    on_hover = rest,
    children = { glyph(icons.music_note, util.choose(playing, theme.ACCENT, theme.DIM), theme.icon.sm, {
        align = "center",
        align_v = "center",
        animate = { foreground = theme.motion.hover },
    }) },
}

local function center(output)
    return row {
        geometry = geometry("bar-center-" .. output),
        hover = hover("bar-center"),
        height = "fill",
        align_h = "center",
        visible = clear_on(output),
        children = { rect {
            height = "fill",
            hover = hovered,
            accessible_name = "Music",
            cursor = util.choose(has_track, "pointer", "default"),
            on_click = function(rect_)
                rest(false)
                if has_track:get() then ui_state.toggle_panel(media_panel.kind, rect_) end
            end,
            -- The visualizer first, so it paints behind the title.
            children = {
                row { height = "fill", align_h = "center", visible = has_track, children = { media } },
                rect {
                    height = "fill",
                    align_h = "center",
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
                },
            },
        } },
    }
end

return {
    indicator = center,
    tooltip = tooltip {
        slot = SLOT,
        -- On the note of a playing track the panel says it.
        hovered = computed({ hovered, noted, playing, has_track }, function(hot, on_note, plays, track)
            return hot and track and not (on_note and plays)
        end),
        max_width = theme.title_width,
        lines = media_state.selected:map(function(player)
            return player and { player.title ~= "" and player.title or player.identity, player.artist } or {}
        end),
    },
}

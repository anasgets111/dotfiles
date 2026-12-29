local theme = require("config.theme")
local util = require("lib.util")
local media = require("modules.bar.indicators.media")
local button = require("modules.bar.button")
local workspaces = require("modules.bar.indicators.workspace_strip")
local caption = require("modules.bar.indicators.active_window")
local media_panel = require("modules.bar.panels.media_panel")
local media_state = require("lib.media")
local ui_state = require("lib.ui_state")
local tooltip = require("components.tooltip")

local SLOT = "media"

local has_track = media_state.selected:map(function(player)
    return player ~= false and player.play_state ~= "stopped"
end)

-- Hidden, the row keeps its last shown rect; zero wide means it is not measured yet.
local center_rect = geometry("bar-center")

-- Hides when the opened workspace strip reaches it. Growth counts from the pass that starts an ease, not the
-- one after it, so the centre hides before the strip gets there; a shrink waits for the ease to settle.
-- ponytail: every output's bar shares these nodes, so monitors of different widths overwrite one
-- measurement. Upgrade: a per-output `child` in `panel_host.lua` with per-output geometry names.
local clear = computed({
    center_rect, geometry("bar-left"), geometry("bar-right"), workspaces.geometry, workspaces.width,
}, function(center, left, right, strip, target)
    local gap = theme.spacing.sm
    local growth = strip.width > 0 and math.max(0, target - strip.width) or 0
    return center.width == 0
        or (left.x + left.width + growth + gap <= center.x and center.x + center.width + gap <= right.x)
end)

local hovered = hover(SLOT)
local showing = ui_state.panel_showing(media_panel.kind)

local center = row {
    geometry = center_rect,
    hover = hover("bar-center"),
    height = "fill",
    align_h = "center",
    visible = clear,
    children = { rect {
        height = "fill",
        hover = hovered,
        accessible_name = "Music",
        cursor = util.choose(has_track, "pointer", "default"),
        on_click = function(rect_)
            if has_track:get() then ui_state.toggle_panel(media_panel.kind, rect_) end
        end,
        -- The visualizer first, so it paints behind the title.
        children = {
            row { height = "fill", align_h = "center", visible = has_track, children = { media } },
            rect {
                geometry = button.place(SLOT, showing),
                height = theme.bar_button_height,
                align_h = "center",
                align_v = "center",
                padding = { left = theme.spacing.sm, right = theme.spacing.sm },
                radius = theme.bar_button_height / 2,
                background = computed({ hovered, has_track, showing }, function(hot, track, open)
                    return hot and track and not open and theme.FILL_HOVER or theme.CLEAR
                end),
                animate = { background = theme.motion.hover },
                children = { caption },
            },
        },
    } },
}

return {
    indicator = center,
    tooltip = tooltip {
        slot = SLOT,
        panel = media_panel.kind,
        hovered = computed({ hovered, has_track }, function(hot, track) return hot and track end),
        max_width = theme.title_width,
        lines = media_state.selected:map(function(player)
            return player and { player.title ~= "" and player.title or player.identity, player.artist } or {}
        end),
    },
}

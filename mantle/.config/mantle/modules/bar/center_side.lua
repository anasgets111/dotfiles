local theme = require("config.theme")
local media = require("modules.bar.indicators.media")
local volume = require("modules.bar.indicators.volume")
local power_menu = require("modules.bar.indicators.power_menu")
local workspaces = require("modules.bar.indicators.workspace_strip")
local window_title_module = require("modules.bar.indicators.active_window")
local media_panel = require("modules.bar.panels.media_panel")
local media_state = require("lib.media")
local ui_state = require("lib.ui_state")

local MEDIA_SLOT = "media_indicator"

local playback_available = media_state.selected:map(function(player)
    return player ~= false and player.play_state ~= "stopped"
end)

-- Hidden, the row keeps its last shown rect; zero wide means it is not measured yet.
local center_rect = geometry("bar-center")

-- Growth counts from the pass that starts an ease, not the one after it, so the centre hides before
-- an indicator reaches it; a shrink waits for the ease to settle.
local function growth(item)
    return computed({ item.geometry, item.width }, function(rect, target)
        return rect.width > 0 and math.max(0, target - rect.width) or 0
    end)
end

-- Hides when a side's indicators reach it, as an expanded pill or volume slider can.
-- ponytail: every output's bar shares these nodes, so monitors of different widths overwrite one
-- measurement. Upgrade: a per-output `child` in `panel_host.lua` with per-output geometry names.
local clear = computed({
    center_rect,
    geometry("bar-left"),
    geometry("bar-right"),
    growth(power_menu.pill),
    growth(workspaces.pill),
    growth(volume),
}, function(center, left, right, power, strip, slider)
    local gap = theme.spacing.sm
    local left_end = left.x + left.width + power + strip
    return center.width == 0
        or (left_end + gap <= center.x and center.x + center.width + gap <= right.x - slider)
end)

return row {
    geometry = center_rect,
    height = "fill",
    align_h = "center",
    align_v = "center",
    visible = clear,
    children = { rect {
        height = "fill",
        align_v = "center",
        hover = hover(MEDIA_SLOT),
        on_hover = function(is_hovered)
            media_panel.set_hover("trigger", is_hovered)
            if is_hovered and playback_available:get() and ui_state.active_modal:get() == ""
                and (not ui_state.panel_open:get() or ui_state.panel_kind:get() == media_panel.kind) then
                ui_state.open_panel(media_panel.kind, hover_rect(MEDIA_SLOT):get())
            end
        end,
        -- The visualizer first, so it paints behind the title.
        children = {
            row {
                height = "fill",
                align_h = "center",
                align_v = "center",
                visible = playback_available,
                children = { media },
            },
            window_title_module,
        },
    } },
}

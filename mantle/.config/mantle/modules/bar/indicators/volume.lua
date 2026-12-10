-- A glyph circle expands to a slider on hover. Drag and wheel set volume; middle-click mutes, and
-- right-click opens the audio panel. Width and ground ease through `animate`, while the percentage
-- appears at once, because `visible` is not a property a tween carries.
local theme = require("config.theme")
local util = require("lib.util")
local audio_lib = require("lib.audio")
local audio_panel = require("modules.bar.panels.audio_panel")
local ui_state = require("lib.ui_state")
local cell = require("components.cell")
local glyph = require("components.glyph")
local swap = require("components.swap")
local slider = require("components.slider")

local SLOT = "volume"
local hovered = hover(SLOT)
local dragging = state("volume_dragging", false)
-- The slider's held value, `-1` when none; the readout follows a drag before PipeWire answers.
local held = state("volume_pending", -1)
local expanded = computed({ hovered, dragging }, function(is_hovered, is_dragging)
    return is_hovered or is_dragging
end)

-- The default output, or an empty table before one exists.
local function sink(audio)
    return audio_lib.default_sink(audio) or {}
end

local function volume(audio)
    return sink(audio).volume
end

-- An item in the status capsule: no ground of its own until hovered.
local ground = util.choose(hovered, theme.GLASS_CONTROL_HOVER, theme.CLEAR)

-- Muted makes the fill inactive, so 60% reads as a grey bar, not purple "loud".
local muted = mantle.audio:map(function(audio) return sink(audio).muted == true end, false)
local fill = util.choose(muted, theme.INACTIVE, theme.ACCENT)
local headroom = util.choose(muted, theme.INACTIVE, theme.RED)

local width = util.choose(expanded, theme.volume_expanded_width, theme.control.sm)
local volume_glyph = mantle.audio:map(audio_lib.volume_glyph, audio_lib.volume_glyph())
local readout = computed({ mantle.audio, held }, function(audio, pending)
    local output = sink(audio)
    if output.volume == nil then
        return "--"
    elseif output.muted then
        return "Muted"
    end
    return string.format("%d%%", math.floor((pending >= 0 and pending or output.volume) + 0.5))
end, "--")

local track = geometry("bar-volume")

return {
    --- Where the slider is heading: `center_side.lua` makes room before the ease reaches it.
    width = width,
    geometry = track,
    indicator = slider {
        geometry = track,
        name = "volume_pending",
        accessible_name = "Volume",
        signal = mantle.audio,
        read = volume,
        on_commit = function(value)
            local output = audio_lib.default_sink(mantle.audio:get())
            if output then
                mantle.audio:set_volume(output.id, value)
                -- After the level, so an unmute is never heard at the old one.
                mantle.audio:set_muted(output.id, false)
            end
        end,
        max = audio_lib.MAX_VOLUME,
        steps = audio_lib.MAX_VOLUME / 5,
        split_at = 100,
        pending = held,
        headroom_color = headroom,
        width = width,
        height = theme.control.sm,
        align_v = "center",
        hover = hovered,
        dragging = dragging,
        radius = theme.item_radius,
        background = ground,
        color = fill,
        fill_visible = expanded,
        animate = { width = theme.animation_ms, background = theme.animation_ms, border_color = theme.animation_ms },
        border_width = theme.border_width,
        border_color = util.choose(ui_state.panel_showing(audio_panel.kind), theme.ACCENT, theme.CLEAR),
        on_click = function(rect, mouse_button)
            local output = audio_lib.default_sink(mantle.audio:get())
            if mouse_button == "middle" and output then
                mantle.audio:toggle_mute(output.id)
            elseif mouse_button == "right" then
                ui_state.toggle_panel(audio_panel.kind, rect)
            end
        end,
        label = function(under)
            ---@cast under Signal<Color>
            local ink = computed({ under, muted }, function(ground_colour, is_muted)
                return is_muted and theme.DIM
                    or theme.text_contrast(ground_colour == theme.CLEAR and theme.GLASS_CONTROL or ground_colour)
            end)
            return row {
                width = "fill",
                height = "fill",
                align_h = "center",
                align_v = "center",
                spacing = theme.spacing.xs,
                children = {
                    swap(volume_glyph, function(shown)
                        return glyph(shown, ink, theme.icon.md, {
                            align_v = "center",
                            font_variations = util.choose(muted, theme.symbol_axes.outline, theme.symbol_axes.filled),
                        })
                    end, { align_v = "center" }),
                    -- A hidden percentage costs no width or spacing gap.
                    cell(readout, ink, theme.font.sm, { align_v = "center", visible = expanded }),
                },
            }
        end,
    },
}

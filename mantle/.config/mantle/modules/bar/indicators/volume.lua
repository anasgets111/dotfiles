-- A pointer that rests on it widens the button to show the level; one on its way past moves nothing under itself.
-- The wheel changes it, a middle click mutes, and a click opens Sound.
local theme = require("config.theme")
local util = require("lib.util")
local audio_lib = require("lib.audio")
local cell = require("components.cell")
local glyph = require("components.glyph")
local swap = require("components.swap")
local button = require("modules.bar.button")
local audio_panel = require("modules.bar.panels.audio_panel")
local ui_state = require("lib.ui_state")

local SLOT = "volume"
local STEP = 5
-- PipeWire answers a notch late, so the next one counts from what the last one asked for.
local ANSWER_SECONDS = 0.5

local function sink(audio)
    return audio_lib.default_sink(audio) or {}
end

local rest, asked, asked_at = 0, 0, -1
local function turn(_, notches)
    local output = sink(mantle.audio:get())
    if output.volume == nil then return end
    -- Touchpad fractions add up, as in `components/slider.lua`.
    local total = (rest * notches < 0 and 0 or rest) + notches
    local whole = math.modf(total + (total < 0 and -1e-4 or 1e-4))
    rest = total - whole
    if whole == 0 then return end
    local now = mantle.clock:now()
    local from = now - asked_at < ANSWER_SECONDS and asked or output.volume
    asked = math.max(0, math.min(audio_lib.MAX_VOLUME, (math.floor(from / STEP + 0.5) + whole) * STEP))
    asked_at = now
    mantle.audio:set_volume(output.id, asked)
    -- After the level, so an unmute is never heard at the old one.
    mantle.audio:set_muted(output.id, false)
end

local muted = mantle.audio:map(function(audio) return sink(audio).muted == true end, false)
local open = ui_state.panel_toggler(audio_panel.kind)
local REST_MS = 250
local resting = computed({ hover(SLOT), delay(hover(SLOT), REST_MS) },
    function(over, rested) return over and rested == true end)
local wide = theme.bar_button_width + theme.spacing.xs + theme.volume_value_width

return {
    indicator = button.new {
        slot = SLOT,
        name = "Volume",
        width = util.choose(resting, wide, theme.bar_button_width),
        content = {
            swap(mantle.audio:map(audio_lib.volume_glyph, audio_lib.volume_glyph()), function(shown)
                return glyph(shown, theme.FG, theme.icon.md, {
                    font_variations = util.choose(muted, theme.symbol_axes.outline, theme.symbol_axes.filled),
                })
            end, { width = theme.icon.md, height = theme.icon.md, align_v = "center" }),
            cell(mantle.audio:map(function(audio)
                local output = sink(audio)
                return output.volume == nil and "None" or output.muted and "Muted"
                    or string.format("%d%%", math.floor(output.volume + 0.5))
            end, ""), mantle.audio:map(function(audio)
                local output = sink(audio)
                return not output.muted and (output.volume or 0) > 100 and theme.PEACH or theme.FG
            end, theme.FG), theme.font.sm, { width = theme.volume_value_width, align = "center", align_v = "center" }),
        },
        on_wheel = turn,
        on = {
            left = open,
            right = open,
            middle = function()
                local output = sink(mantle.audio:get())
                if output.id then mantle.audio:toggle_mute(output.id) end
            end,
        },
        open = ui_state.panel_showing(audio_panel.kind),
    },
}

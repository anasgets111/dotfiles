-- Output and Microphone cards, each its default device with one switcher, then the apps playing.
-- The sections live in `modules/bar/panels/audio/`.
local theme = require("config.theme")
local icons = require("config.icons")
local audio_lib = require("lib.audio")
local panel_header = require("components.panel_header")
local panel_empty_state = require("components.panel_empty_state")
local picker = require("modules.bar.panels.audio.picker")
local mixer = require("modules.bar.panels.audio.mixer")

local KIND = "audio"

local body = {
    panel_header {
        title = "Audio",
        icon = mantle.audio:map(audio_lib.volume_glyph, icons.vol_none),
        active = mantle.audio:map(function(audio)
            local sink = audio_lib.default_sink(audio)
            return sink ~= nil and sink.volume ~= nil and not sink.muted
        end, false),
        -- The cards below name the device and level; the header says only what plays.
        subtitle = mixer.playing,
    },
    panel_empty_state("Audio unavailable", mantle.audio:map(function(audio)
        return #audio.sinks == 0 and #audio.sources == 0
    end, false)),
    picker.output,
    picker.input,
    mixer.body,
}

return {
    kind = KIND,
    width = theme.audio_panel_width,
    keyboard = "on_demand",
    body = body,
    tooltips = picker.tooltips,
}

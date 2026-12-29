-- The output's level leads, then where it plays, the microphone, and every app that plays or records.
-- The sections live in `modules/bar/panels/audio/`.
local theme = require("config.theme")
local icons = require("config.icons")
local panel_header = require("components.panel_header")
local panel_empty_state = require("components.panel_empty_state")
local devices = require("modules.bar.panels.audio.devices")
local mixer = require("modules.bar.panels.audio.mixer")

return {
    kind = "audio",
    keyboard = "on_demand",
    spacing = 0,
    body = {
        panel_header { title = "Sound", bottom = theme.spacing.lg },
        panel_empty_state("No sound devices found", mantle.audio:map(function(audio)
            return #audio.sinks == 0 and #audio.sources == 0
        end, true), { icon = icons.vol_none }),
        devices.output,
        devices.input,
        column { width = "fill", margin = { top = theme.spacing.xl }, visible = mixer.visible, children = { mixer } },
        devices.others,
    },
}

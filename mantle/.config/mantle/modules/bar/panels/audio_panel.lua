-- The output's level leads, then where it plays, the microphone, and every app that plays or records.
-- The sections live in `modules/bar/panels/audio/`.
local theme = require("config.theme")
local icons = require("config.icons")
local actions = require("lib.actions")
local ui_state = require("lib.ui_state")
local panel_header = require("components.panel_header")
local panel_empty_state = require("components.panel_empty_state")
local devices = require("modules.bar.panels.audio.devices")
local mixer = require("modules.bar.panels.audio.mixer")

local KIND = "audio"

-- The last line's own air is part of the room under it, as `panel_row`'s `foot`.
local mixer_margin = devices.others.visible:map(function(more)
    return { top = theme.spacing.lg, bottom = more and 0 or -theme.spacing.md }
end)
devices.input.margin = computed({ devices.others.visible, mixer.visible, devices.recording },
    function(more, playing, live)
        return { bottom = live and not more and not playing and -theme.spacing.md or 0 }
    end)

actions.add {
    id = "sound",
    name = "Sound",
    icon = icons.vol_high,
    group = "",
    at = 1,
    kind = "panel",
    words = "volume, audio, speakers, speaker, microphone, mic, output, outputs, headphones, headphone",
    run = function() ui_state.open_from_bar(KIND) end,
}

return {
    kind = KIND,
    keyboard = "on_demand",
    spacing = 0,
    body = {
        panel_header { title = "Sound", bottom = theme.spacing.lg },
        panel_empty_state("No sound devices found", devices.none, { icon = icons.vol_none }),
        devices.output,
        devices.input,
        column { width = "fill", margin = mixer_margin, visible = mixer.visible, children = { mixer } },
        devices.others,
    },
}

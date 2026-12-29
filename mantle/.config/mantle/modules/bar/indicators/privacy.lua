-- What is watching or listening. A muted microphone stays, so it can be unmuted from here; the other two
-- only tell.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local audio_lib = require("lib.audio")
local button = require("modules.bar.button")
local tooltip = require("components.tooltip")

local mic_muted = mantle.audio:map(function(audio)
    local source = audio_lib.active_device(audio.sources)
    return source ~= nil and source.muted
end, false)
local mic_shown = computed({ mantle.privacy, mic_muted }, function(privacy, muted)
    return #privacy.microphone_users > 0 or muted
end, false)

---@return Node
local function alert(slot, name, glyph, visible, on)
    local node = button.new {
        slot = slot, name = name, glyph = glyph, filled = true, color = theme.PEACH, visible = visible, on = on,
    }
    return node --[[@as Node]]
end
local function used(field)
    return mantle.privacy:map(function(privacy) return #privacy[field] > 0 end, false)
end

return {
    shown = computed({ mantle.privacy, mic_shown }, function(privacy, mic)
        return mic or #privacy.camera_users > 0 or #privacy.screencast_users > 0
    end, false),
    ground = theme.with_opacity(theme.PEACH, theme.opacity.light),
    indicator = row {
        height = "fill",
        children = {
            alert("privacy_camera", "Camera in use", icons.camera, used("camera_users")),
            -- Muting does not end the capture, so the button stays up.
            alert("privacy_microphone", "Microphone", util.choose(mic_muted, icons.mic_muted, icons.mic), mic_shown, {
                left = function()
                    local source = audio_lib.active_device((mantle.audio:get() or {}).sources)
                    if source then mantle.audio:toggle_mute(source.id) end
                end,
            }),
            alert("privacy_screenshare", "Screen sharing in progress", icons.screenshare, used("screencast_users")),
        },
    },
    tooltips = {
        tooltip { slot = "privacy_camera", text = "Camera in use" },
        tooltip {
            slot = "privacy_microphone",
            text = util.choose(mic_muted, "Microphone muted", "Microphone in use"),
            detail = util.choose(mic_muted, "Click to unmute", "Click to mute"),
        },
        tooltip { slot = "privacy_screenshare", text = "Screen sharing in progress" },
    },
}

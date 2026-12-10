local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local audio_lib = require("lib.audio")
local icon_button = require("components.icon_button")
local tooltip = require("components.tooltip")

local function users_of(field)
    return function(privacy)
        return #privacy[field] > 0
    end
end

local function alert(glyph, field, slot)
    return icon_button(glyph, nil, {
        slot = slot,
        state = "override",
        reveal = theme.spacing.sm,
        background = theme.RED,
        visible = mantle.privacy:map(users_of(field), false),
    })
end

-- The microphone shows while active or muted, so a muted one stays reachable to unmute. Muted is
-- peach with a struck-through glyph, live is red with the plain one.
local mic_muted = mantle.audio:map(function(audio)
    local source = audio_lib.active_device(audio.sources)
    return source ~= nil and source.muted
end, false)
local mic_shown = computed({ mantle.privacy, mic_muted }, function(privacy, muted)
    return users_of("microphone_users")(privacy) or muted
end, false)

-- Held past the last alert, so its exit can play.
local any_now = computed({ mantle.privacy, mic_shown }, function(privacy, mic)
    return mic or users_of("camera_users")(privacy) or users_of("screencast_users")(privacy)
end, false)
local any_shown = util.linger(any_now, theme.animation_ms)

local mic_tooltip = tooltip({
    slot = "privacy_microphone",
    text = mic_muted:map(function(muted)
        return muted and "Microphone muted" or "Microphone in use"
    end),
})

local camera_tooltip = tooltip({ slot = "privacy_camera", text = "Camera in use" })

local screenshare_tooltip = tooltip({
    slot = "privacy_screenshare", text = "Screen sharing in progress",
})

-- Camera and screencast circles are readouts. The microphone circle toggles source mute, which does
-- not end capture, so it stays up.
local indicator = row {
    align_v = "center",
    spacing = theme.spacing.sm,
    -- Invisible children leave layout, but the row still takes the bar's gap, so the group
    -- hides itself. Keyed on `mic_shown`: a muted microphone appears without a user.
    visible = any_shown,
    children = {
        alert(icons.camera, "camera_users", "privacy_camera"),
        icon_button(util.choose(mic_muted, icons.mic_muted, icons.mic), function()
            local source = audio_lib.active_device((mantle.audio:get() or {}).sources)
            if source then
                mantle.audio:toggle_mute(source.id)
            end
        end, {
            slot = "privacy_microphone",
            accessible_name = "Microphone",
            state = "override",
            reveal = theme.spacing.sm,
            background = util.choose(mic_muted, theme.PEACH, theme.RED),
            visible = mic_shown,
        }),
        alert(icons.screenshare, "screencast_users", "privacy_screenshare"),
    },
}

return {
    indicator = indicator,
    tooltips = { camera_tooltip, mic_tooltip, screenshare_tooltip },
}

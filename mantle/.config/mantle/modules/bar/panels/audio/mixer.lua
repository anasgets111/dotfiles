-- What plays and what records, each with its level. Its name opens the devices it can move to.
local theme = require("config.theme")
local util = require("lib.util")
local audio_lib = require("lib.audio")
local section_list = require("components.section_list")
local rows = require("modules.bar.panels.audio.rows")

-- speech-dispatcher's `sd_*` output modules hold idle streams open forever, so they stay out.
local function shown(audio, recording)
    return util.filter(audio.apps, function(app)
        return app.recording == recording and not (app.binary or ""):match("^sd_")
    end)
end

local function entry_of(applications, app)
    return util.app_entry(applications, app.binary) or util.app_entry(applications, app.process_name)
        or util.app_entry(applications, app.name)
end

-- Live volume and mute stay off the row item so dragging a slider never rebuilds the list.
local mixer_rows = mantle.audio:map(function(audio)
    local out = {}
    for _, direction in ipairs(audio_lib.DIRECTIONS) do
        local devices = audio[direction.devices]
        util.add_section(out, direction.is_input and "Recording now" or "Playing now",
            util.map(shown(audio, direction.is_input), function(app)
                local target = util.find(devices, function(device) return device.id == app.target end)
                return {
                    id = app.id,
                    binary = app.binary,
                    process_name = app.process_name,
                    name = app.name,
                    icon = app.icon,
                    direction = direction,
                    -- Only news: a device that is not where everything else goes.
                    elsewhere = target and not target.active and audio_lib.device_name(target) or "",
                    choosable = #devices > 0,
                    key = "app-" .. app.id,
                    height = rows.HEIGHT,
                }
            end))
    end
    return out
end, {})

local function mixer_row(item)
    local id, direction = item.id, item.direction
    local fallback = item.name or item.process_name or "Unknown"
    local app = mantle.applications:map(function(applications)
        local entry = entry_of(applications, item)
        return { icon = entry and entry.icon or item.icon or "", name = entry and entry.name or fallback }
    end, { icon = item.icon or "", name = fallback })
    local name = app:map(function(found) return found.name end)
    local function find(audio)
        return util.find(audio and audio.apps, function(stream) return stream.id == id end)
    end
    return rows.level_row {
        key = "app_" .. id,
        name = name,
        title = name,
        note = item.elsewhere,
        leading = icon {
            name = app:map(function(found)
                return { found.icon, direction.is_input and "audio-input-microphone" or "audio-x-generic" }
            end),
            size = theme.icon.lg,
            align_h = "center",
            align_v = "center",
        },
        is_input = direction.is_input,
        find = find,
        set_volume = function(value) mantle.audio:set_app_volume(id, value) end,
        set_muted = function(muted) mantle.audio:set_app_muted(id, muted) end,
        choosable = item.choosable,
        choices = function()
            local audio = mantle.audio:get() --[[@as AudioState]]
            local stream = find(audio)
            local pinned = stream and stream.pinned_to
            local function option(label, device)
                return {
                    label = label,
                    detail = device and audio_lib.device_kind(device),
                    active = pinned == (device and device.id),
                    run = function() mantle.audio:set_app_target(id, device and device.id) end,
                }
            end
            return {
                title = (direction.is_input and "Record " or "Play ") .. name:get()
                    .. (direction.is_input and " from" or " on"),
                options = util.concat({ option("Same as the rest") }, util.map(audio[direction.devices], function(device)
                    return option(audio_lib.device_name(device) or "?", device)
                end)),
            }
        end,
    }
end

return section_list(mixer_rows, "audio_mixer", mixer_row, {
    visible = mixer_rows:map(function(items) return #items > 0 end),
})

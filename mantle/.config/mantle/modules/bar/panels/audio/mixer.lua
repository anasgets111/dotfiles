-- App streams, a flat list under its section label. An app's device name opens the devices it can
-- move to under it.
local icons = require("config.icons")
local util = require("lib.util")
local audio_lib = require("lib.audio")
local section_header = require("components.section_header")
local section_list = require("components.section_list")
local rows = require("modules.bar.panels.audio.rows")

-- speech-dispatcher's `sd_*` output modules hold idle streams open forever, so they stay out.
local function shown(audio)
    return util.filter(audio.apps, function(app) return not (app.binary or ""):match("^sd_") end)
end

local app_picker = rows.open_picker:map(function(key)
    return key:match("^app%-") and key or ""
end)

local function entry_of(applications, app)
    return util.app_entry(applications, app.binary) or util.app_entry(applications, app.process_name)
        or util.app_entry(applications, app.name)
end

local mixer_rows = computed({ mantle.audio, app_picker }, function(audio, open_key)
    local out = {}
    for _, app in ipairs(shown(audio)) do
        local devices = app.recording and audio.sources or audio.sinks
        local default = audio_lib.active_device(devices)
        local target = util.find(devices, function(device) return device.id == app.target end)
        local open = open_key == "app-" .. app.id
        -- Live volume and mute stay off the row item so dragging a slider never rebuilds the list.
        out[#out + 1] = {
            id = app.id,
            binary = app.binary,
            process_name = app.process_name,
            name = app.name,
            icon = app.icon,
            recording = app.recording,
            -- Where it plays: its linked device, else the default it will reach.
            device = (app.recording and "records " or "plays on ")
                .. (audio_lib.device_name(target or default) or "no device"),
            -- Default counts as a choice, so any device makes two.
            choosable = #devices > 0,
            key = "app-" .. app.id,
            height = rows.LEVEL_HEIGHT,
        }
        local follows = app.pinned_to == nil
        if open then
            out[#out + 1] = {
                kind = "target",
                app = app.id,
                title = "Default",
                icon = icons.auto,
                active = follows,
                key = "target-" .. app.id .. "-default",
                height = rows.OPTION_HEIGHT,
            }
            for _, device in ipairs(devices) do
                out[#out + 1] = {
                    kind = "target",
                    app = app.id,
                    device = device.id,
                    title = audio_lib.device_name(device) or "?",
                    icon = audio_lib.audio_device_glyph(device, app.recording),
                    active = device.id == app.pinned_to,
                    key = "target-" .. app.id .. "-" .. device.id,
                    height = rows.OPTION_HEIGHT,
                }
            end
        end
    end
    return out
end, {})

local function mixer_row(item)
    if item.kind == "target" then
        return rows.option_row(item, function()
            mantle.audio:set_app_target(item.app, item.device)
            rows.open_picker:set("")
        end)
    end
    local app_id = item.id
    local fallback_name = item.name or item.process_name or "Unknown"
    local app_meta = mantle.applications:map(function(applications)
        local entry = entry_of(applications, item)
        return {
            icon = (entry and entry.icon) or item.icon or "",
            name = (entry and entry.name) or fallback_name,
        }
    end, { icon = item.icon or "", name = fallback_name })
    local icon_name = app_meta:map(function(meta) return meta.icon end)
    local fallback_glyph = rows.glyph(item.recording and icons.mic or icons.music_note)
    return rows.level_row {
        key = "app_" .. tostring(app_id),
        leading = rect {
            width = rows.GRID.icon,
            height = rows.GRID.icon,
            align_v = "center",
            children = icon_name:map(function(name)
                return {
                    name ~= "" and icon { name = name, size = rows.GRID.icon, align_v = "center" } or fallback_glyph,
                }
            end),
        },
        title = app_meta:map(function(meta) return meta.name end),
        picker = { key = "app-" .. app_id, label = item.device, choosable = item.choosable },
        find = function(audio)
            return util.find(audio and audio.apps, function(stream) return stream.id == app_id end)
        end,
        set_volume = function(value) mantle.audio:set_app_volume(app_id, value) end,
        set_muted = function(muted) mantle.audio:set_app_muted(app_id, muted) end,
        is_input = item.recording,
    }
end

local count = mantle.audio:map(function(audio) return #shown(audio) end, 0)

local list_node = section_list(mixer_rows, "audio_mixer", mixer_row)

-- The header's live line: the one app playing by name, else how many.
local playing = computed({ mantle.audio, mantle.applications }, function(audio, applications)
    local apps = util.filter(shown(audio), function(app) return not app.recording end)
    if #apps == 0 then
        return "Nothing playing"
    elseif #apps > 1 then
        return string.format("%d apps playing", #apps)
    end
    local app = apps[1]
    local entry = entry_of(applications, app)
    return string.format("%s playing", entry and entry.name or app.name or app.process_name or "1 app")
end, "")

return {
    playing = playing,
    -- Rows inset by a card's padding, so their titles share the cards' edge.
    body = column {
        width = "fill",
        visible = count:map(function(n) return n > 0 end),
        children = {
            section_header("Apps"),
            column { width = "fill", padding = { left = rows.GRID.pad, right = rows.GRID.pad }, children = { list_node } },
        },
    },
}

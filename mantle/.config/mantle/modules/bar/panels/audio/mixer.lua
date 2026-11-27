-- App streams. One or two show inline; three or more sit behind a disclosure. An app's device
-- name opens the devices it can move to under it.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local audio_lib = require("lib.audio")
local glyph = require("components.glyph")
local panel_row = require("components.panel_row")
local panel_card = require("components.panel_card")
local reveal = require("components.reveal")
local disclosure = require("lib.disclosure")
local rows = require("modules.bar.panels.audio.rows")

local INLINE_MAX = 2

local mixer_open = disclosure.state("audio_mixer_open", false)

-- speech-dispatcher's `sd_*` output modules hold idle streams open forever, so they stay out.
local function shown(audio)
    return util.filter((audio and audio.apps) or {}, function(app) return not (app.binary or ""):match("^sd_") end)
end

local app_picker = rows.open_picker:map(function(key)
    return key:match("^app%-") and key or ""
end)

local mixer_rows = computed({ mantle.audio, app_picker }, function(audio, open_key)
    if not audio or not audio.apps then
        return {}
    end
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
            device = audio_lib.device_name(target or default) or "No device",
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
                    icon = audio_lib.audio_device_glyph(device, app.recording)
                        or (app.recording and icons.mic or icons.speaker),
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
        local entry = util.app_entry(applications, item.binary)
            or util.app_entry(applications, item.process_name)
            or util.app_entry(applications, item.name)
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
        badge = item.recording and glyph(icons.mic, theme.DIM, theme.icon.sm, {
            align_v = "center",
            visible = icon_name:map(function(name) return name ~= "" end),
        }) or nil,
    }
end

local count = mantle.audio:map(function(audio) return #shown(audio) end, 0)

local list_node = list {
    width = "fill",
    max_height = mixer_rows:map(function(items)
        return util.fit_height(items, theme.panel_list_height, theme.spacing.sm, function(item)
            return item.height
        end)
    end),
    scroll = scroll("audio_mixer"),
    animate = { scroll = theme.scroll_ease },
    spacing = theme.spacing.sm,
    items = mixer_rows,
    each = mixer_row,
    key = function(item)
        return item.key
    end,
}

local heading = panel_row {
    slot = "audio-mixer",
    height = rows.GRID.row_height,
    leading = rows.icon_column(rows.glyph(icons.mixer)),
    title = "Application mixer",
    subtitle = util.label(count, function(n) return string.format("%d active", n) end),
    expanded = mixer_open,
    visible = count:map(function(n) return n > INLINE_MAX end),
}

return {
    -- Apps playing, not recording, for the panel header.
    playing = mantle.audio:map(function(audio)
        return #util.filter(shown(audio), function(app) return not app.recording end)
    end, 0),
    -- Carded like Output and Microphone, heading included, so every section shares one grid.
    body = panel_card({
        reveal(heading, list_node, computed({ count, mixer_open }, function(n, open)
            return n <= INLINE_MAX or open
        end), { slot = "audio-mixer" }),
    }, {
        width = "fill",
        padding = rows.GRID.pad,
        visible = count:map(function(n) return n > 0 end),
    }),
}

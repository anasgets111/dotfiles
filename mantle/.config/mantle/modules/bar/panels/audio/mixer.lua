-- What plays and what records, each with its level. Its name opens the devices it can move to.
local theme = require("config.theme")
local util = require("lib.util")
local audio_lib = require("lib.audio")
local section_list = require("components.section_list")
local devices = require("modules.bar.panels.audio.devices")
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

-- One row for each app, or for each thing it plays where their titles differ. Streams nothing tells apart
-- share a row, which moves them together.
local function streams_of(audio, applications, direction)
    local out, by_key, named = {}, {}, {}
    for _, app in ipairs(shown(audio, direction.is_input)) do
        local entry = entry_of(applications, app)
        local name = entry and entry.name or app.name or app.process_name or "Unknown"
        local key = table.concat({ name, app.media_name or "", app.target or "" }, "\n")
        local row = by_key[key]
        if row then
            row.ids[#row.ids + 1] = app.id
        else
            row = {
                ids = { app.id },
                name = name,
                icon = entry and entry.icon or app.icon or "",
                title = app.media_name or "",
                target = app.target
            }
            by_key[key], out[#out + 1] = row, row
            named[name] = named[name] or {}
            named[name][row.title] = true
        end
    end
    for _, row in ipairs(out) do
        local titles = named[row.name]
        if next(titles, next(titles)) == nil then row.title = "" end
    end
    return out
end

-- Live volume and mute stay off the row item so dragging a slider never rebuilds the list.
local mixer_rows = computed({ mantle.audio, mantle.applications }, function(audio, applications)
    local out = {}
    for _, direction in ipairs(audio_lib.DIRECTIONS) do
        local available = audio[direction.devices]
        util.add_section(out, direction.is_input and "Recording now" or "Playing now",
            util.map(streams_of(audio, applications, direction), function(row)
                local target = util.find(available, function(device) return device.id == row.target end)
                -- Only news: a device that is not where everything else goes.
                local elsewhere = target and not target.active and audio_lib.device_name(target) or ""
                return {
                    ids = row.ids,
                    name = row.name,
                    icon = row.icon,
                    direction = direction,
                    note = elsewhere .. (elsewhere ~= "" and row.title ~= "" and ", " or "") .. row.title,
                    choosable = #available > 1,
                    key = "app-" .. row.ids[1],
                    height = rows.HEIGHT,
                }
            end))
    end
    return out
end, {})

local function mixer_row(item)
    local ids, name, direction = item.ids, item.name, item.direction
    -- What its streams say together: the loudest level, and muted only when all are.
    local function find(audio)
        local found
        for _, stream in ipairs(audio and audio.apps or {}) do
            if util.find(ids, function(id) return id == stream.id end) then
                found = found or { muted = true, pinned_to = stream.pinned_to }
                found.muted = found.muted and stream.muted
                found.volume = stream.volume and math.max(stream.volume, found.volume or 0) or found.volume
            end
        end
        return found
    end
    local function each(run)
        for _, id in ipairs(ids) do run(id) end
    end
    return rows.level_row {
        key = "app_" .. ids[1],
        name = name,
        title = name,
        note = item.note,
        leading = icon {
            name = { item.icon, direction.is_input and "audio-input-microphone" or "audio-x-generic" },
            size = theme.icon.lg,
            align_h = "center",
            align_v = "center",
        },
        is_input = direction.is_input,
        find = find,
        set_volume = function(value) each(function(id) mantle.audio:set_app_volume(id, value) end) end,
        set_muted = function(muted) each(function(id) mantle.audio:set_app_muted(id, muted) end) end,
        choosable = item.choosable,
        choices = item.choosable and function()
            local audio = mantle.audio:get() --[[@as AudioState]]
            local pinned = (find(audio) or {}).pinned_to
            local function option(label, device)
                return {
                    label = label,
                    detail = device and audio_lib.device_kind(device),
                    active = pinned == (device and device.id),
                    run = function()
                        each(function(id) mantle.audio:set_app_target(id, device and device.id) end)
                    end,
                }
            end
            return {
                title = (direction.is_input and "Record " or "Play ") .. name
                    .. (direction.is_input and " from" or " on"),
                options = util.concat({ option("Same as the rest") }, util.map(audio[direction.devices], function(device)
                    return option(audio_lib.device_name(device) or "?", device)
                end)),
            }
        end or nil,
    }
end

-- Two rows and part of the next stay beside an open fold.
local LEAST = theme.section_header_height + 2 * rows.HEIGHT + theme.list_peek
return section_list(mixer_rows, "audio_mixer", mixer_row, {
    visible = mixer_rows:map(function(items) return #items > 0 end),
    max_height = computed({ mixer_rows, devices.others_height }, function(items, taken)
        return util.fit_height(items, math.max(LEAST, theme.panel_list_height - taken), 0, function(item)
            return item.height or theme.section_header_height + (item.follows and theme.spacing.xl or 0)
        end, theme.list_peek)
    end, 0),
})

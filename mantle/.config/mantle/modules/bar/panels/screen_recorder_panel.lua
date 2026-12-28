-- Idle: two capture buttons, the audio choice (the setting a recording cannot fix afterwards), the
-- video settings folded into one row, the last recording to drag out, and the folder. While a capture runs, its controls and the folder.
local util = require("lib.util")
local theme = require("config.theme")
local icons = require("config.icons")
local panel_row = require("components.panel_row")
local panel_header = require("components.panel_header")
local panel_action_icon = require("components.panel_action_icon")
local segmented = require("components.segmented")
local labelled = require("components.labelled")
local action_button = require("components.action_button")
local callout = require("components.callout")
local store = require("lib.store")
local ui_state = require("lib.ui_state")
local disclosure = require("lib.disclosure")
local recorder = require("lib.screen_recording")

local KIND = "screen_recorder"

local AUDIO_LABELS = { off = "No audio", desktop = "Desktop", mic = "Desktop + mic" }

-- `fallback` repeats `lib/store.lua`'s default, because an older `state.json` can lack a key and
-- leave a bar with no selected segment.
local AUDIO = {
    key = "audio",
    title = "audio",
    fallback = "desktop",
    options = { "off", "desktop", "mic" },
    format = function(source) return AUDIO_LABELS[source] end,
}
local VIDEO = {
    {
        key = "quality",
        title = "quality",
        fallback = "high",
        options = { "low", "medium", "high" },
        format = util.humanize,
    },
    {
        key = "fps",
        title = "frame rate",
        fallback = 60,
        options = { 30, 60, 120 },
        format = function(rate) return string.format("%d fps", rate) end,
    },
    { key = "container", title = "format", fallback = "mp4", options = { "mp4", "mkv" }, format = string.upper },
}

local settings_expanded = disclosure.state("recorder_settings_expanded", false)

-- `nil` for a saved value that is not one of the options.
local function chosen(group, settings)
    local saved = settings[group.key] or group.fallback
    return util.find(group.options, function(option) return option == saved end)
end

-- Keeps the three choices visible in the row without opening it.
local settings_summary = store.screen_recorder:map(function(settings)
    local words = {}
    for _, group in ipairs(VIDEO) do
        local value = chosen(group, settings)
        words[#words + 1] = value and group.format(value)
    end
    return table.concat(words, " · ")
end)

local mode = recorder.mode
local idle = util.is(mode, "idle")
local paused = util.is(mode, "paused")
local failed = computed({ mode, recorder.failure }, function(current, failure)
    return current == "idle" and failure ~= ""
end)

-- A monitor by model where it has one; the connector otherwise.
local function screen_name(screens, output)
    local found = util.find(screens, function(screen) return screen.name == output end)
    return found and found.model ~= "" and found.model or output
end

-- The time is the line's point while a capture runs. The capture is named only where it says
-- something: a region, or which screen when there is more than one.
local status_text = computed(
    { mode, recorder.elapsed_text, recorder.capture_label, recorder.failure, recorder.monitor, mantle.screens },
    function(current, elapsed, label, failure, output, screens)
        if current == "starting" then
            return "Starting…"
        elseif current ~= "idle" then
            local runs = {
                { text = current == "paused" and "Paused · " or "Recording · " },
                { text = elapsed,                                              bold = true, color = theme.FG },
            }
            local region = label:match("^Region")
            if region or #screens > 1 and label ~= "" then
                runs[#runs + 1] = { text = " · " .. (region and label or screen_name(screens, label)) }
            end
            return runs
        elseif failure ~= "" then
            return "Couldn't record"
        elseif output == "" then
            return "No focused screen"
        end
        return #screens > 1 and "Ready · Screen records " .. screen_name(screens, output) or "Ready"
    end
)

-- Each setting has one label and one segmented control.
local function option_group(group, visible)
    return labelled(group.title, nil, segmented {
        slot = "recorder-" .. group.key,
        tone = "subtle",
        options = group.options,
        value = store.screen_recorder:map(function(settings) return chosen(group, settings) end),
        format = group.format,
        on_select = function(value)
            recorder.set_setting(group.key, value)
        end,
    }, visible)
end

local video_children = util.map(VIDEO, option_group)

local function capture(target)
    return function()
        ui_state.close_panel()
        recorder.start(target)
    end
end

local function wide_button(label, on_activate, slot, icon, opts)
    opts = opts or {}
    opts.width, opts.height, opts.glyph = "fill", theme.control.lg, icon
    return action_button(label, on_activate, slot, opts)
end

local last_recording = panel_row {
    title = "Last recording",
    icon = icons.play,
    subtitle = recorder.saved_path:map(function(path) return "Drag to share · " .. (path:match("[^/]+$") or "") end),
    slot = "recorder-last",
    visible = computed({ mode, recorder.saved_path }, function(current, path)
        return current == "idle" and path ~= ""
    end),
    on_activate = function()
        ui_state.close_panel()
        process.detach("xdg-open", { recorder.saved_path:get() })
    end,
}
last_recording.on_drag_out = function()
    -- The panel's click catcher covers the screen, so it has to go before anything can take the drop.
    ui_state.close_panel()
    return { files = { recorder.saved_path:get() } }
end

local body = {
    panel_header {
        title = "Screen recorder",
        subtitle = status_text,
        icon = computed({ mode, failed }, function(current, broke)
            return current == "paused" and icons.record_paused or broke and icons.warning
                or icons.record_start
        end),
        -- Red marks an active capture or a failed one, not "off".
        accent = computed({ mode, failed }, function(current, broke)
            return current == "paused" and theme.PEACH
                or (current == "recording" or broke) and theme.RED or theme.ACCENT
        end),
    },

    -- One row per mode; the others take no space.
    row {
        width = "fill",
        spacing = theme.spacing.sm,
        visible = idle,
        children = {
            wide_button("Region", capture("selection"), "recorder-region", icons.region),
            wide_button("Screen", capture(), "recorder-screen", icons.screen,
                { disabled = recorder.monitor:map(function(output) return output == "" end) }),
        },
    },
    wide_button("Cancel", recorder.stop, "recorder-cancel", icons.close,
        { tone = "quiet", visible = util.is(mode, "starting") }),
    row {
        width = "fill",
        spacing = theme.spacing.sm,
        visible = recorder.recording,
        children = {
            wide_button(util.choose(paused, "Resume", "Pause"), recorder.toggle_pause, "recorder-pause",
                util.choose(paused, icons.play, icons.pause)),
            wide_button("Stop", recorder.stop, "recorder-stop", icons.stop, { tone = "danger" }),
        },
    },

    callout(icons.warning, recorder.failure, {
        visible = failed,
        trailing = panel_action_icon(icons.close, recorder.dismiss_failure,
            { slot = "recorder-failure-dismiss", tint = theme.RED }),
    }),

    option_group(AUDIO, idle),
    panel_row {
        title = "Video",
        icon = icons.tune,
        subtitle = settings_summary,
        slot = "recorder-settings",
        visible = idle,
        expanded = settings_expanded,
        details = column {
            width = "fill",
            spacing = theme.spacing.md,
            children = video_children,
        },
    },

    last_recording,
    panel_row {
        title = "Open recordings",
        icon = icons.folder_play,
        subtitle = recorder.directory:map(function(dir)
            local home = os.getenv("HOME") or ""
            if home ~= "" and dir:sub(1, #home) == home then
                return "~" .. dir:sub(#home + 1)
            end
            return dir
        end),
        slot = "recorder-folder",
        on_activate = function()
            ui_state.close_panel()
            recorder.open_directory()
        end,
    },
}

return { kind = KIND, body = body }

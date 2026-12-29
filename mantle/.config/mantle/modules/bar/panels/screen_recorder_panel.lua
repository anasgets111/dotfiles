-- Two tiles that start a recording, the sound to take with it, the last recording to play or drag out, and the folder.
-- While one runs, its time and its two buttons.
local util = require("lib.util")
local theme = require("config.theme")
local icons = require("config.icons")
local cell = require("components.cell")
local glyph = require("components.glyph")
local hero = require("components.hero")
local tile = require("components.tile")
local capture_icon = require("components.capture_icon")
local panel_row = require("components.panel_row")
local panel_header = require("components.panel_header")
local segmented = require("components.segmented")
local action_button = require("components.action_button")
local callout = require("components.callout")
local ui_state = require("lib.ui_state")
local settings = require("lib.settings")
local recorder = require("lib.screen_recording")

local KIND = "screen_recorder"

local mode = recorder.mode
local paused = util.is(mode, "paused")
local audio = recorder.OPTIONS.audio

-- A monitor by model where it has one; the connector otherwise.
local function screen_name(screens, output)
    local found = util.find(screens, function(screen) return screen.name == output end)
    return found and found.model ~= "" and found.model or output
end

local function capture(target)
    return function()
        ui_state.close_panel()
        recorder.start(target)
    end
end

local function open(path)
    ui_state.close_panel()
    process.detach("xdg-open", { path })
end

-- ## Ready
-- Which screen a click takes, where there is a choice, or why it takes none.
local screen_note = computed({ recorder.monitor, mantle.screens }, function(output, screens)
    return output == "" and "Click a window first to choose the screen"
        or #screens > 1 and "Screen records " .. screen_name(screens, output) or ""
end, "")

local thumb = theme.recording_thumb
local last_slot = "recorder-last"
local last_recording = panel_row {
    title = "Last recording",
    note = hover(last_slot):map(function(hot) return hot and recorder.saved_path:get():match("[^/]+$") or "" end),
    subtitle = "Click to play, drag to share",
    leading = rect {
        width = thumb.width,
        height = thumb.height,
        align_v = "center",
        radius = theme.radius.sm,
        clip = "rounded",
        background = theme.FILL,
        children = {
            image {
                width = "fill",
                height = "fill",
                source = recorder.thumbnail,
                async = true,
                visible = recorder.thumbnail:map(function(path) return path ~= "" end),
            },
            glyph(icons.play, theme.FG, theme.icon.lg, {
                align = "center", align_v = "center", font_variations = theme.symbol_axes.filled,
            }),
        },
    },
    height = thumb.height + theme.spacing.lg,
    slot = last_slot,
    visible = recorder.saved_path:map(function(path) return path ~= "" end),
    on_activate = function() open(recorder.saved_path:get()) end,
}
last_recording.on_drag_out = function()
    -- The panel's click catcher covers the screen, so it has to go before anything can take the drop.
    ui_state.close_panel()
    return { files = { recorder.saved_path:get() } }
end

local ready = {
    callout(recorder.failure, {
        on_dismiss = recorder.dismiss_failure,
        slot = "recorder-failure-dismiss",
        bottom = theme.spacing.md,
    }),
    row {
        width = "fill",
        spacing = theme.spacing.sm,
        children = {
            tile {
                slot = "recorder-region",
                size = "tall",
                picture = capture_icon("region", "ring", theme.icon.xl),
                label = "Region",
                on_activate = capture("selection"),
            },
            tile {
                slot = "recorder-screen",
                size = "tall",
                picture = capture_icon("screen", "ring", theme.icon.xl),
                label = "Screen",
                on_activate = capture(),
                disabled = recorder.monitor:map(function(output) return output == "" end),
            },
        },
    },
    rect {
        width = "fill",
        padding = { top = theme.spacing.sm },
        visible = screen_note:map(function(text) return text ~= "" end),
        children = { cell(screen_note, theme.DIM, theme.font.xs, { width = "fill", align = "center" }) },
    },
    rect { height = theme.spacing.lg },
    segmented {
        slot = "recorder-audio",
        options = audio.values,
        value = recorder.setting("audio"),
        labels = audio.labels,
        hug = true,
        width = "fill",
        on_select = function(value) recorder.set_setting("audio", value) end,
    },
    rect { height = theme.spacing.sm },
    last_recording,
    panel_row {
        title = "Open recordings",
        icon = icons.folder_open,
        value = recorder.directory:map(function(dir)
            local home = os.getenv("HOME") or ""
            return home ~= "" and dir:sub(1, #home) == home and "~" .. dir:sub(#home + 1) or dir
        end),
        slot = "recorder-folder",
        on_activate = function()
            ui_state.close_panel()
            recorder.open_directory()
        end,
    },
    panel_row {
        title = "Recording settings",
        icon = icons.settings,
        value = recorder.summary,
        top = theme.spacing.md,
        chevron = true,
        slot = "recorder-settings",
        on_activate = function() settings.open("recording") end,
    },
}

-- ## Starting
local starting = {
    hero {
        icon = icons.record_dot,
        title = "Starting",
        detail = "Drag over a region, or click a screen",
    },
    action_button("Cancel", recorder.stop, "recorder-cancel", { width = "fill", height = theme.control.lg }),
}

-- ## Recording
local function wide(label, on_activate, slot, icon, tone)
    return action_button(label, on_activate, slot,
        {
            width = "fill", height = theme.control.lg, glyph = icon, filled = true, tone = tone,
        })
end

local live = {
    hero {
        number = recorder.elapsed_text,
        -- By its digits, so a tick never moves the words beside it.
        number_width = recorder.elapsed_text:map(function(text)
            local _, colons = text:gsub(":", "")
            return math.ceil(theme.font.xxl * (0.62 * (#text - colons) + 0.24 * colons))
        end),
        title = util.choose(paused, "Paused", "Recording"),
        title_color = util.choose(paused, theme.PEACH, theme.RED),
        -- An hour's number leaves a region's size and its sound two lines.
        detail_lines = 2,
        detail = computed({ recorder.capture_label, mantle.screens, recorder.setting("audio") },
            function(label, screens, sound)
                local what = label:match("^Region") and label or #screens > 1 and screen_name(screens, label) or "Screen"
                return what .. ", " .. (audio.labels[sound] or audio.labels.desktop):lower()
            end, ""),
    },
    row {
        width = "fill",
        spacing = theme.spacing.sm,
        children = {
            wide(util.choose(paused, "Resume", "Pause"), recorder.toggle_pause, "recorder-pause",
                util.choose(paused, icons.play, icons.pause)),
            wide("Stop and save", function()
                -- The popup that offers the file shows only once the panel is out of its corner.
                ui_state.close_panel()
                recorder.stop()
            end, "recorder-stop", icons.stop, "main"),
        },
    },
}

local function view(name, children)
    return column { id = "recorder-" .. name, width = "fill", children = children }
end
local VIEWS = { idle = view("ready", ready), starting = view("starting", starting), recording = view("live", live) }
VIEWS.paused = VIEWS.recording

return {
    kind = KIND,
    spacing = 0,
    body = {
        panel_header { title = "Record", bottom = theme.spacing.lg },
        rect { width = "fill", children = mode:map(function(now) return { VIEWS[now] } end) },
    },
}

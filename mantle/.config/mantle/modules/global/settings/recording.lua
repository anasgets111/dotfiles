-- Starts a recording and sets up the next one. `lib/screen_recording.lua` does the work.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local settings = require("lib.settings")
local ui_state = require("lib.ui_state")
local recorder = require("lib.screen_recording")
local cell = require("components.cell")
local glyph = require("components.glyph")
local tile = require("components.tile")
local callout = require("components.callout")
local capture_icon = require("components.capture_icon")
local segmented = require("components.segmented")
local action_button = require("components.action_button")
local parts = require("modules.global.settings.parts")

local PAGE = "recording"

local mode = recorder.mode
local idle = util.is(mode, "idle")
local paused = util.is(mode, "paused")
local starting = util.is(mode, "starting")

-- One setting of the next recording.
local function option(name, key, words, opts)
    opts = opts or {}
    local choices = recorder.OPTIONS[key]
    return parts.line(PAGE, name, segmented {
        slot = "settings-recorder-" .. key,
        options = choices.values,
        labels = opts.labels,
        format = choices.format,
        value = recorder.setting(key),
        on_select = function(value) recorder.set_setting(key, value) end,
        width = parts.CONTROL,
    }, { words = words, sub = opts.sub })
end

-- ## Files
-- The recorder's own names, `<screen>_<day>-<n>`, so other videos in the folder do not count.
local files = computed({ mantle.folders, recorder.directory, recorder.recording }, function(folders, directory)
    local folder = folders.watched[directory]
    return util.filter(folder and folder.entries,
        function(entry) return entry.name:find("_%d%d%d%d%d%d%d%d%-%d+%.m[pk][4v]$") ~= nil end)
end, {})
-- The one being written is not a recording yet.
local newest = computed({ files, recorder.saved_path, recorder.recording, recorder.output_path },
    function(list, saved, up, writing)
        local best = { path = saved, modified = 0 }
        for _, entry in ipairs(list) do
            if entry.modified >= best.modified and not (up and entry.path == writing) then best = entry end
        end
        return best.path
    end)

local function space(bytes)
    return bytes >= 1e9 and string.format("%.1f GB", bytes / 1e9) or string.format("%.0f MB", math.max(1, bytes / 1e6))
end

local HOME = os.getenv("HOME") or ""
local folder_words = recorder.directory:map(function(directory)
    return HOME ~= "" and directory:sub(1, #HOME) == HOME and "~" .. directory:sub(#HOME + 1) or directory
end)

local function leave(run)
    return function()
        ui_state.close_modal(settings.KIND)
        run()
    end
end

local last = parts.line(PAGE, "Last recording", nil, { sub = "Click to play, drag to share", words = "share, play" })
table.insert(last.children, 1, rect {
    width = theme.recording_thumb.width,
    height = theme.recording_thumb.height,
    align_v = "center",
    radius = theme.radius.sm,
    clip = "rounded",
    background = theme.FILL,
    children = { image {
        width = "fill",
        height = "fill",
        source = recorder.thumbnail,
        async = true,
        -- It belongs to this session's last recording; the folder may hold a newer one.
        visible = computed({ newest, recorder.saved_path, recorder.thumbnail }, function(path, saved, picture)
            return picture ~= "" and path == saved
        end),
    }, glyph(icons.play, theme.FG, theme.icon.lg, { align = "center", align_v = "center", font_variations = theme.symbol_axes.filled }) },
})
-- Room round the picture, as in the panel; the line beside it is as tall.
last.height = theme.recording_thumb.height + theme.spacing.lg
last.visible = newest:map(function(path) return path ~= "" end)
last.hover = hover("settings-last-recording")
last.background = util.choose(last.hover, theme.FILL, theme.CLEAR)
last.on_click = util.on_left(leave(function() process.detach("xdg-open", { newest:get() }) end))
last.on_drag_out = function()
    -- The window's catcher covers the screen, so it has to go before anything can take the drop.
    ui_state.close_modal(settings.KIND)
    return { files = { newest:get() } }
end

local folder = parts.line(PAGE, "Recordings folder",
    action_button("Open", leave(recorder.open_directory), "settings-recordings-open"),
    { sub = folder_words, words = "videos" })
folder.height = last.height

-- ## The state in words
local headline = mode:map(function(now)
    return now == "idle" and "Ready to record" or now == "starting" and "Starting" or now == "paused" and "Paused" or
        "Recording now"
end)
local detail = computed({ mode, files, recorder.taking }, function(now, list, taking)
    if now ~= "idle" then return now == "starting" and recorder.STARTING or taking end
    local size = 0
    for _, entry in ipairs(list) do size = size + entry.size end
    return #list == 0 and "No recordings yet"
        or string.format("%d %s, %s", #list, #list == 1 and "recording" or "recordings", space(size))
end)

local stop = row {
    align_v = "center",
    spacing = theme.spacing.sm,
    children = {
        action_button("Cancel", recorder.stop, "settings-recorder-cancel", { visible = starting }),
        action_button(util.choose(paused, "Resume", "Pause"), recorder.toggle_pause, "settings-recorder-pause",
            { glyph = util.choose(paused, icons.play, icons.pause), filled = true, visible = recorder.recording }),
        action_button("Stop and save", leave(recorder.stop), "settings-recorder-stop",
            { tone = "main", glyph = icons.stop, filled = true, visible = recorder.recording }),
    },
}

local record_region, record_screen = leave(function() recorder.start("selection") end), leave(recorder.start)
local no_screen = recorder.monitor:map(function(output) return output == "" end)
local function needs_idle() return not idle:get() and "Already recording" or nil end
settings.add(PAGE, "Record a region", "start recording, capture",
    { run = record_region, does = "Asks which part, then starts recording", needs = needs_idle })
settings.add(PAGE, "Record the screen", "start recording, capture", {
    run = record_screen,
    does = "Starts at once, on the screen you are using",
    needs = function() return needs_idle() or no_screen:get() and "No screen to record" or nil end,
})
local start = row {
    width = "fill",
    spacing = theme.spacing.sm,
    visible = idle,
    children = {
        parts.lit("Record a region", tile {
            slot = "settings-record-region", picture = capture_icon("region", "ring", theme.icon.xl), label = "Region", size = "tall",
            on_activate = record_region,
        }),
        parts.lit("Record the screen", tile {
            slot = "settings-record-screen", picture = capture_icon("screen", "ring", theme.icon.xl), label = "Screen", size = "tall",
            disabled = no_screen, on_activate = record_screen,
        }),
    },
}

local running = row {
    width = "fill",
    height = theme.tile_tall,
    padding = { left = theme.spacing.xl, right = theme.spacing.xl },
    spacing = theme.spacing.lg,
    radius = theme.radius.md,
    background = theme.WELL,
    align_v = "center",
    visible = util.choose(idle, false, true),
    children = {
        -- Nothing is timed until something is chosen.
        rect { width = "fill", align_v = "center", children = {
            glyph(icons.record_dot, theme.FG, theme.icon.xxl, { visible = starting }),
            cell(recorder.elapsed_text, util.choose(paused, theme.PEACH, theme.RED), theme.font.xxl,
                { bold = true, width = "fill", visible = recorder.recording }),
        } },
        stop,
    },
}

return {
    live = computed({ mode, recorder.summary, headline },
        function(now, summary, words) return now == "idle" and summary or words end),
    node = parts.page(PAGE, { title = headline, detail = detail }, {
        callout(recorder.failure, {
            visible = computed({ mode, recorder.failure },
                function(now, failure) return now == "idle" and failure ~= "" end),
            on_dismiss = recorder.dismiss_failure,
            slot = "settings-recorder-failure",
            bottom = theme.spacing.lg,
        }),
        start,
        column {
            width = "fill",
            padding = { top = theme.spacing.sm },
            visible = computed({ idle, recorder.screen_note }, function(ready, text) return ready and text ~= "" end),
            children = { cell(recorder.screen_note, theme.DIM, theme.font.xs, { width = "fill", align = "center" }) },
        },
        running,
        parts.section("Next recording"),
        option("Quality", "quality", "video"),
        option("Frame rate", "fps", "fps", { labels = { [30] = "30", [60] = "60", [120] = "120" } }),
        option("Format", "container", "file type", { sub = "MKV survives a crash" }),
        option("Sound", "audio", "recording sound, audio, microphone",
            { labels = { off = "None", desktop = "Desktop", mic = "With mic" } }),
        parts.section("Files"),
        parts.pair(
            folder,
            last),
    }),
}

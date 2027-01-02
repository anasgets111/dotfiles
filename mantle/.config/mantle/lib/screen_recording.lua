-- One `gpu-screen-recorder` on a region or a whole output, pausable, saved with a notification
-- offering to play it. `session_process` holds the child across reloads and `mantle.processes`
-- reports it, so no launch script, lock file or poll. The config owns the argv, file name, pause
-- arithmetic and notification.
local store = require("lib.store")
local util = require("lib.util")
local settings = require("lib.settings")
local actions = require("lib.actions")
local icons = require("config.icons")

local RECORDER = "screen-recorder"
-- Used until `xdg-user-dir` answers, or without it.
local FALLBACK_DIRECTORY = (os.getenv("HOME") or "") .. "/Videos"

-- `SIGINT` makes it write the container's index on the way out; the default `SIGTERM` would leave an
-- unplayable file. The Supervisor uses it too when the session ends under a live recording.
local recorder = session_process { name = RECORDER, stop_signal = "INT" }

-- The panel's three words are not the encoder's five levels.
local QUALITY = { low = "medium", medium = "high", high = "very_high" }

-- `default_output|default_input` is one argument: the recorder mixes both sources itself.
local AUDIO = {
    off = {},
    desktop = { "-a", "default_output", "-ac", "aac" },
    mic = { "-a", "default_output|default_input", "-ac", "aac" },
}

-- What a recording can be set to, for the panel and Settings. A `fallback` repeats `lib/store.lua`'s default,
-- because an older `state.json` can lack a key.
local OPTIONS = {
    audio = {
        fallback = "desktop",
        values = { "off", "desktop", "mic" },
        labels = { off = "No sound", desktop = "Desktop sound", mic = "Desktop and mic" },
    },
    quality = { fallback = "high", values = { "low", "medium", "high" }, format = util.humanize },
    fps = { fallback = 60, values = { 30, 60, 120 }, format = function(rate) return string.format("%d fps", rate) end },
    container = { fallback = "mp4", values = { "mp4", "mkv" }, format = string.upper },
}
-- The value of `key` in use; `nil` for a saved one that is not an option.
local function setting(key)
    local option = OPTIONS[key]
    return store.screen_recorder:map(function(held)
        local saved = held[key] or option.fallback
        return util.find(option.values, function(value) return value == saved end)
    end)
end
-- "High, 60 fps".
local summary = computed({ setting("quality"), setting("fps") }, function(quality, fps)
    local words = { quality and OPTIONS.quality.format(quality) }
    words[#words + 1] = fps and OPTIONS.fps.format(fps)
    return table.concat(words, ", ")
end)

-- View facts the Supervisor cannot know, having been handed an argv: what this capture takes, its sound, since
-- the stored one is already the next recording's, and the file being written.
local capture_label = state("recorder_label", "")
local capture_sound = state("recorder_sound", "")
local output_path = state("recorder_path", "")
local saved_path = state("recorder_saved_path", "")
-- A picture from it, one file for the session.
local thumbnail = state("recorder_thumbnail", "")

-- The capture being asked for: `"starting"` from the press until the recorder answers, `slurp` included;
-- `"cancelled"` once a stop is asked for in that time, obeyed as soon as there is something to stop; else
-- `""`. `state`, because a reload can fall between the press and the answer.
local attempt = state("recorder_attempt", "")

-- Why the last attempt produced no recording: a refused launch or a recorder that died. Kept until
-- the next attempt or a dismissal, so the panel can say it after the notification is gone.
local failure = state("recorder_failure", "")

-- The `slurp` in flight, so `stop` has something to cancel. A reload kills it and runs its callback.
local selecting = nil

-- Pause arithmetic, which no process reports: `paused_at` stamps an open pause, and ending it moves
-- `began_at` forward by its length. Every stamp is `mantle.clock:now()`,
-- including the start, since durations only compare within one origin. `state`, so they survive a
-- reload; a replaced Renderer resets them and its paused seconds count as recorded.
local paused_at = state("recorder_paused_at", 0)
local began_at = state("recorder_began_at", 0)

local recording = recorder.running:map(function(up)
    return up == true
end)
-- What the panel and the bar button draw.
local mode = computed({ recording, paused_at, attempt }, function(up, open_since, trying)
    return up and (open_since > 0 and "paused" or "recording") or trying ~= "" and "starting" or "idle"
end)

-- The default output.
local monitor = mantle.workspaces:map(util.focused_output, "")

-- Which screen a click on Screen takes, where there is a choice, or why it takes none.
local screen_note = computed({ monitor, mantle.screens }, function(output, screens)
    return output == "" and "Click a window first to choose the screen"
        or #screens > 1 and "Screen records " .. settings.screen_name(output):gsub("^Laptop", "the laptop") or ""
end, "")

-- What the recording under way takes: "Region 640x480, no sound".
local taking = computed({ capture_label, capture_sound, mantle.screens }, function(label, sound, screens)
    local what = label:match("^Region") and label or #screens > 1 and settings.screen_name(label) or "Screen"
    local heard = OPTIONS.audio.labels[sound]
    return heard and what .. ", " .. heard:lower() or what
end, "")

-- A config has no XDG lookup, so ask the tool, once per session. Watching the folder lets a new
-- file's number count past the ones already there.
local directory = state("recorder_directory", "")
local function use_directory(dir)
    dir = dir:gsub("/$", "")
    directory:set(dir)
    -- The recorder does not create its output folder, so make it before the first take.
    process.run("mkdir", { "-p", dir }, function() end, function(code)
        if code ~= nil then
            mantle.folders:watch(dir)
        end
    end)
end
if directory:get() == "" then
    process.capture("xdg-user-dir", { "VIDEOS" }, function(line, code)
        if code == 0 then
            use_directory(util.trim(line))
        end
    end)
else
    use_directory(directory:get())
end

-- `<output>_<day>-<n>`: one past the highest `n` this output already has today.
local function file_stem(dir, output)
    local prefix = string.format("%s_%s-", output, os.date("%Y%m%d"))
    local pattern = "^" .. prefix:gsub("%p", "%%%0") .. "(%d+)%."
    local highest = 0
    local listing = ((mantle.folders:get() or {}).watched or {})[dir]
    for _, entry in ipairs((listing and listing.entries) or {}) do
        highest = math.max(highest, tonumber(entry.name:match(pattern)) or 0)
    end
    return prefix .. (highest + 1)
end

local function session_of(payload)
    return ((payload or {}).sessions or {})[RECORDER]
end

---@type TimerHandle?
local start_check = nil

-- The recorder answered: `error` is why it did not come up, `nil` that it did.
local function answered(error)
    if start_check then
        start_check:cancel()
    end
    attempt:set("")
    if error then
        failure:set(error)
    end
end

-- The same start error twice running is no change, so nothing is pushed for the second.
local function check_start()
    start_check = timer(2000, function()
        local session = session_of(mantle.processes:get())
        if attempt:get() ~= "" and not (session and session.running) then
            local error = session and session.start_error or ""
            answered(error ~= "" and error or "The recorder did not start")
        end
    end)
end
-- A reload drops the timer but keeps `attempt`.
if attempt:get() ~= "" then
    check_start()
end

local function set_setting(key, value)
    store:set("screen_recorder", util.with(store.screen_recorder:get(), key, value))
end

local function elapsed_of(now, began, open_since)
    return began > 0 and math.max(0, (open_since > 0 and open_since or now) - began) or 0
end

local elapsed_text = computed(
    { mantle.clock, began_at, paused_at, recording },
    function(system, began, open_since, up)
        return up and util.clock(elapsed_of(system.monotonic, began, open_since)) or ""
    end,
    ""
)

-- Name the file after the capture's output, with the extension of the container the panel chose.
-- The label defaults to the output.
local function launch(target, output, label)
    local held = store.screen_recorder:get()
    local container = held.container or "mp4"
    local sound = AUDIO[held.audio] and held.audio or OPTIONS.audio.fallback
    local dir = directory:get() ~= "" and directory:get() or FALLBACK_DIRECTORY
    local path = string.format("%s/%s.%s", dir, file_stem(dir, output), container)

    local args = util.concat({
        "-w", target,
        "-o", path,
        "-q", QUALITY[held.quality] or "very_high",
        -- `math.floor`: a rate round-tripped through JSON comes back a float, and `-f 60.0` is refused.
        "-f", tostring(math.floor(tonumber(held.fps) or 60)),
        "-cursor", "yes",
        -- Without a working VAAPI/NVENC driver it exits 52 instead of encoding on the CPU.
        "-fallback-cpu-encoding", "yes",
        -- Otherwise it logs fps once a second; errors still reach the log.
        "-v", "no",
    }, AUDIO[sound])

    capture_label:set(label or output)
    capture_sound:set(sound)
    output_path:set(path)
    paused_at:set(0)
    began_at:set(mantle.clock:now())
    attempt:set("starting")
    recorder:start("gpu-screen-recorder", args)
    check_start()
end

local function busy()
    return recording:get() or attempt:get() ~= ""
end

-- `"selection"` puts `slurp` on screen first; `-o` makes a click take the whole output. Its stdout
-- is the output and region, and a non-zero exit is Escape, a cancel rather than a failure.
local function start(target)
    if busy() then
        return
    end
    failure:set("")
    if target ~= "selection" then
        local output = monitor:get()
        if output == "" then
            return
        end
        launch(output, output)
        return
    end

    -- One a reload armed for the selection it ended would fail this one.
    if start_check then start_check:cancel() end
    attempt:set("starting")
    selecting = process.capture("slurp", { "-o", "-f", "%o %wx%h+%x+%y" }, function(region, code)
        selecting = nil
        -- A killed `slurp` may still have exited cleanly with a region.
        local cancelled = attempt:get() == "cancelled"
        attempt:set("")
        local output, box = util.trim(region or ""):match("^(%S+) (%S+)$")
        if cancelled or code ~= 0 or box == nil then
            return
        end
        -- A click is exactly an output's logical box; capture that output by name.
        for _, screen in ipairs(mantle.screens:get()) do
            if box == string.format("%dx%d+%d+%d", screen.width, screen.height, screen.x, screen.y) then
                launch(output, output)
                return
            end
        end
        -- `-w <WxH+X+Y>`: this version deprecates `-w region -region ...` and writes nothing for it.
        launch(box, output, string.format("Region %s", box:match("^[^+]*")))
    end)
end

local function stop()
    if recording:get() then
        recorder:signal("INT")
        return
    end
    -- Nothing is up yet, so record the refusal: the selection callback and the `running` edge read it.
    if attempt:get() ~= "" then
        attempt:set("cancelled")
        if selecting then
            selecting:kill()
        end
    end
end

-- One press, whatever is in flight. Returns what the press did,
-- not the state after it, which still reads "starting" until `slurp`'s exit callback runs.
local function toggle()
    if busy() then
        local did = recording:get() and "stopped" or "cancelled"
        stop()
        return did
    end
    start("selection")
    return "starting"
end

-- `mantle call rec.toggle`: the same decision the indicator makes. The returned word names the
-- press, not the recording, which is all a terminal caller can be told synchronously.
action("rec.toggle", toggle)

local idle = recording:map(function(up) return not up end)
actions.add {
    id = "record-region",
    name = "Record a region",
    capture = { "region", "ring" },
    group = "Screen",
    at = 4,
    words = "screen recorder, capture",
    visible = idle,
    after_close = true,
    run = function() start("selection") end,
}
actions.add {
    id = "record-screen",
    name = "Record the screen",
    capture = { "screen", "ring" },
    group = "Screen",
    at = 5,
    words = "screen recorder, capture",
    visible = idle,
    after_close = true,
    run = function() start() end,
}
actions.add {
    id = "stop-recording",
    name = "Stop and save recording",
    icon = icons.stop,
    group = "Screen",
    at = 6,
    words = "stop recording, record, recording, finish",
    visible = recording,
    run = stop,
}

-- `SIGUSR2` either way; which edge it was is this config's bookkeeping.
local function toggle_pause()
    if not recording:get() then
        return
    end
    recorder:signal("USR2")
    local open_since = paused_at:get()
    if open_since > 0 then
        -- Zero after a replaced Renderer: the start is unknown, and stays so.
        local began = began_at:get()
        began_at:set(began > 0 and began + mantle.clock:now() - open_since or 0)
        paused_at:set(0)
    else
        paused_at:set(mantle.clock:now())
    end
end

-- Every end, not only a requested one: a recorder that died on its own still wrote a file. Exit zero
-- means the index was written and there is something to offer; anything else is a refusal that would
-- otherwise announce a missing file. `-A default=Play` arms the popup body;
-- `notify-send` blocks until the popup expires and prints the chosen key.
local function announce_saved(exit_code)
    local path = output_path:get()
    if path == "" then
        return
    end

    -- `nil` is a signal: killed or crashed, so the file has no index.
    if exit_code ~= 0 then
        failure:set("The recorder stopped unexpectedly. Try again")
        process.detach("notify-send", {
            "-a", "Screen Recorder",
            "-i", "media-record",
            "-u", "critical",
            "Recording failed",
            failure:get(),
        })
        return
    end

    saved_path:set(path)
    thumbnail:set("")
    local picture = (os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/mantle-recording.png"
    process.run("ffmpegthumbnailer", { "-i", path, "-o", picture, "-s", "256" }, function() end, function(code)
        if code == 0 and saved_path:get() == path then thumbnail:set(picture) end
    end)
    local duration = util.clock(elapsed_of(mantle.clock:now(), began_at:get(), paused_at:get()))
    process.capture("notify-send", {
        "-a", "Screen Recorder",
        "-i", "media-record",
        "-t", "5000",
        "-e",
        "-A", "default=Play",
        "-A", "play=Play",
        "-A", "folder=Open folder",
        "Recording saved, " .. duration,
        "In " .. (path:match("([^/]+)/[^/]+$") or "your home folder"),
    }, function(chosen)
        local key = util.trim(chosen or "")
        if key == "default" or key == "play" then
            process.detach("xdg-open", { path })
        elseif key == "folder" then
            process.detach("xdg-open", { path:match("^(.*)/") })
        end
    end)
end

-- Both edges the Supervisor can report: it came up, or `start_error` says why it did not.
mantle.processes:on_change(function(current, previous)
    local was = session_of(previous)
    local now = session_of(current)
    if now == nil then
        return
    end
    if now.running then
        local cancelled = attempt:get() == "cancelled"
        answered()
        -- The press arrived before there was a process to signal; this is the first moment there is.
        if cancelled then
            -- Nothing to announce: this early the signal can also kill it before it writes a file.
            output_path:set("")
            recorder:signal("INT")
        end
        return
    end
    -- The edge, not the field: `start_error` stays set until the next `start`, so a later push would
    -- read an old failure as this attempt's.
    if now.start_error ~= "" and now.start_error ~= ((was or {}).start_error or "") then
        answered(now.start_error)
    end
    if was ~= nil and was.running then
        announce_saved(now.exit_code)
        paused_at:set(0)
    end
end)

return {
    recording = recording,
    mode = mode,
    elapsed_text = elapsed_text,
    taking = taking,
    STARTING = "Drag over a region, or click a screen",
    screen_note = screen_note,
    output_path = output_path,
    failure = failure,
    saved_path = saved_path,
    thumbnail = thumbnail,
    OPTIONS = OPTIONS,
    setting = setting,
    summary = summary,
    dismiss_failure = function() failure:set("") end,
    monitor = monitor,
    directory = directory,
    set_setting = set_setting,
    start = start,
    stop = stop,
    toggle = toggle,
    toggle_pause = toggle_pause,
    open_directory = function()
        local dir = directory:get()
        if dir ~= "" then
            process.detach("xdg-open", { dir })
        end
    end,
}

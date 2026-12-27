-- One `gpu-screen-recorder` on a region or a whole output, pausable, saved with a notification
-- offering to play it. `session_process` holds the child across reloads and `mantle.processes`
-- reports it, so no launch script, lock file or poll. The config owns the argv, file name, pause
-- arithmetic and notification.
local store = require("lib.store")
local util = require("lib.util")

local RECORDER = "screen-recorder"
-- `xdg-user-dir`'s own answer without `user-dirs.dirs`.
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

-- View facts the Supervisor cannot know, having been handed an argv: what the panel calls this
-- capture, and the file being written.
local capture_label = state("recorder_label", "")
local output_path = state("recorder_path", "")
local saved_path = state("recorder_saved_path", "")

-- Between asking for a capture and the recorder answering; `slurp` alone is a whole subprocess of
-- user interaction.
local starting = state("recorder_starting", false)

-- Why the last attempt produced no recording: a refused launch or a recorder that died. Kept until
-- the next attempt or a dismissal, so the panel can say it after the notification is gone.
local failure = state("recorder_failure", "")

-- The `slurp` in flight, so `stop` has something to cancel. Not `state`: a handle is this
-- generation's, and an in-place reload re-requires this module and loses it.
local selecting = nil

-- A stop asked for while `starting`. `state`, because the press and the moment it can be obeyed are
-- not the same evaluation: `slurp` may exit with a good region after the kill, the Supervisor may not
-- have reported `running` yet, and a reload drops `selecting` while the child lives on.
local cancelled = state("recorder_cancelled", false)

-- Pause arithmetic, which no process reports: `paused_total` banks finished pauses and `paused_at`
-- stamps an open one, elapsed being the difference. Every stamp is `mantle.clock:now()`,
-- including the start, since durations only compare within one origin. `state`, so they survive a
-- reload; a replaced Renderer resets them and its paused seconds count as recorded.
local paused_total = state("recorder_paused_total", 0)
local paused_at = state("recorder_paused_at", 0)
local began_at = state("recorder_began_at", 0)

local recording = recorder.running:map(function(up)
    return up == true
end)
local paused = paused_at:map(function(at)
    return at > 0
end)

-- The default output: only the focused monitor carries `focused_workspace`.
local monitor = mantle.workspaces:map(function(workspaces)
    if workspaces and workspaces.outputs then
        for _, out in ipairs(workspaces.outputs) do
            if out.focused_workspace ~= nil then
                return out.name
            end
        end
    end
    return ""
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
    process.run("xdg-user-dir", { "VIDEOS" }, function(line)
        local trimmed = util.trim(line)
        if trimmed ~= "" then
            use_directory(trimmed)
        end
    end, function(code)
        if code ~= nil and directory:get() == "" then
            use_directory(FALLBACK_DIRECTORY)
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
        start_check = nil
    end
    starting:set(false)
    if error then
        failure:set(error)
        -- It never came up, so there is nothing left for a pending cancel to stop.
        cancelled:set(false)
    end
end

-- The same start error twice running is no change, so nothing is pushed for the second.
local function check_start()
    start_check = timer(2000, function()
        start_check = nil
        local session = session_of(mantle.processes:get())
        if starting:get() and not (session and session.running) then
            local error = session and session.start_error or ""
            answered(error ~= "" and error or "The recorder did not start")
        end
    end)
end
-- A reload drops the timer, and a `slurp` with its callback, but keeps `starting`.
if starting:get() then
    check_start()
end

local function set_setting(key, value)
    store:set("screen_recorder", util.with(store.screen_recorder:get(), key, value))
end

local function format_elapsed(seconds)
    seconds = math.max(0, math.floor(seconds))
    local hours = math.floor(seconds / 3600)
    local minutes = math.floor(seconds / 60) % 60
    if hours > 0 then
        return string.format("%d:%02d:%02d", hours, minutes, seconds % 60)
    end
    return string.format("%d:%02d", minutes, seconds % 60)
end

local function elapsed_of(now, began, banked, open_since)
    if began <= 0 then
        return 0
    end
    local held = banked + (open_since > 0 and (now - open_since) or 0)
    return math.max(0, now - began - held)
end

local elapsed_text = computed(
    { mantle.clock, began_at, paused_total, paused_at, recording },
    function(system, began, banked, open_since, up)
        return up and system and system.monotonic and
            format_elapsed(elapsed_of(system.monotonic, began, banked, open_since)) or ""
    end,
    ""
)

-- Name the file after the capture's output, with the extension of the container the panel chose.
-- The label defaults to the output.
local function launch(target, output, label)
    local settings = store.screen_recorder:get()
    settings = type(settings) == "table" and settings or {}
    local container = settings.container or "mp4"
    local dir = directory:get() ~= "" and directory:get() or FALLBACK_DIRECTORY
    local path = string.format("%s/%s.%s", dir, file_stem(dir, output), container)

    local args = util.concat({
        "-w", target,
        "-o", path,
        "-q", QUALITY[settings.quality] or "very_high",
        -- `math.floor`: a rate round-tripped through JSON comes back a float, and `-f 60.0` is refused.
        "-f", tostring(math.floor(tonumber(settings.fps) or 60)),
        "-cursor", "yes",
        -- Without a working VAAPI/NVENC driver it exits 52 instead of encoding on the CPU.
        "-fallback-cpu-encoding", "yes",
        -- Otherwise it logs fps once a second; errors still reach the log.
        "-v", "no",
    }, AUDIO[settings.audio] or AUDIO.desktop)

    capture_label:set(label or output)
    output_path:set(path)
    paused_total:set(0)
    paused_at:set(0)
    began_at:set(mantle.clock:now())
    starting:set(true)
    recorder:start("gpu-screen-recorder", args)
    check_start()
end

-- `"selection"` puts `slurp` on screen first; `-o` makes a click take the whole output. Its stdout
-- is the output and region, and a non-zero exit is Escape, a cancel rather than a failure.
local function start(mode)
    if recording:get() or starting:get() then
        return
    end
    failure:set("")
    if mode ~= "selection" then
        local output = monitor:get()
        if output == "" then
            return
        end
        launch(output, output)
        return
    end

    starting:set(true)
    selecting = process.capture("slurp", { "-o", "-f", "%o %wx%h+%x+%y" }, function(region, code)
        selecting = nil
        starting:set(false)
        local output, box = util.trim(region or ""):match("^(%S+) (%S+)$")
        -- Before the exit status: a killed `slurp` may still have exited cleanly with a region.
        if cancelled:get() then
            cancelled:set(false)
            return
        end
        if code ~= 0 or box == nil then
            return
        end
        -- A click is exactly an output's logical box; capture that output by name.
        for _, screen in ipairs(mantle.screens:get() or {}) do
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
    if starting:get() then
        cancelled:set(true)
        if selecting then
            selecting:kill()
        end
    end
end

-- One press, whatever is in flight; the indicator cannot see `starting`. Returns what the press did,
-- not the state after it, which still reads "starting" until `slurp`'s exit callback runs.
local function toggle()
    if recording:get() or starting:get() then
        local did = recording:get() and "stopped" or "cancelled"
        stop()
        return did
    end
    -- Clear a cancel nothing consumed, so a stale flag cannot eat this capture.
    cancelled:set(false)
    start("selection")
    return "starting"
end

-- `mantle call rec.toggle`: the same decision the indicator makes. The returned word names the
-- press, not the recording, which is all a terminal caller can be told synchronously.
action("rec.toggle", toggle)

-- `SIGUSR2` either way; which edge it was is this config's bookkeeping.
local function toggle_pause()
    if not recording:get() then
        return
    end
    recorder:signal("USR2")
    local open_since = paused_at:get()
    if open_since > 0 then
        paused_total:set(paused_total:get() + (mantle.clock:now() - open_since))
        paused_at:set(0)
    else
        paused_at:set(mantle.clock:now())
    end
end

-- Every end, not only a requested one: a recorder that died on its own still wrote a file. Exit zero
-- means the index was written and there is something to offer; anything else is a refusal that would
-- otherwise announce a missing file. `-A default=Play` arms the popup body and draws no second
-- button; `notify-send` blocks until the popup expires and prints the chosen key.
local function announce_saved(exit_code)
    local path = output_path:get()
    if path == "" then
        return
    end
    local name = path:match("[^/]+$")

    -- `nil` is a signal: killed or crashed, so the file has no index.
    if exit_code ~= 0 then
        local ending = exit_code and "exited with code " .. exit_code or "stopped unexpectedly"
        failure:set(string.format("The recorder %s; mantle log has its error", ending))
        process.detach("notify-send", {
            "-a", "Screen Recorder",
            "-i", "media-record",
            "-u", "critical",
            "Recording failed",
            string.format("gpu-screen-recorder %s; see the shell's log", ending),
        })
        return
    end

    saved_path:set(path)
    local duration = format_elapsed(elapsed_of(mantle.clock:now(), began_at:get(), paused_total:get(), paused_at:get()))
    process.capture("notify-send", {
        "-a", "Screen Recorder",
        "-i", "media-record",
        "-t", "5000",
        "-e",
        "-A", "default=Play",
        "-A", "play=Play",
        "Recording saved",
        string.format("%s · %s", duration, name),
    }, function(chosen)
        local key = util.trim(chosen or "")
        if key == "default" or key == "play" then
            process.detach("xdg-open", { path })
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
        answered()
        -- The press arrived before there was a process to signal; this is the first moment there is.
        if cancelled:get() then
            cancelled:set(false)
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
        paused_total:set(0)
        paused_at:set(0)
    end
end)

return {
    recording = recording,
    paused = paused,
    elapsed_text = elapsed_text,
    capture_label = capture_label,
    starting = starting,
    failure = failure,
    saved_path = saved_path,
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

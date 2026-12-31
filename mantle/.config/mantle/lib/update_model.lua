-- The update run as pure data: transitions, phase, look and copy. `lib/updates.lua` stores the run and
-- runs the effects.
local util = require("lib.util")

local M = {}

-- Seconds without an `installing` push before a started install counts as never started.
M.WATCHDOG = 10

-- Pacman, polkit and curl output to plain words, strongest first: a mirror that failed before another
-- served the file must not outrank the real cause.
local FAILURE_PHRASES = {
    { "Authorization cancelled",                     "request dismissed" },
    { "Authorization refused",                       "not authorized" },
    { "Another package manager is running",          "unable to lock database" },
    { "Files conflict with another package",         "conflicting files" },
    { "Not enough disk space",                       "not enough free disk space",   "no space left" },
    { "A package failed its signature check",        "invalid or corrupted package", "signature from" },
    { "A mirror is missing a file. Try again later", "error: 404" },
    { "Couldn't download. Check the connection",     "failed retrieving",            "could not resolve host", "connection refused", "timed out" },
    { "Authentication failed",                       "authentication" },
}

-- pkexec exits 126 when its prompt is dismissed and 127 when no agent answers.
local EXIT_REASONS = { [126] = "Authorization cancelled", [127] = "No password prompt appeared" }

local function copy(run, changes)
    local new = {}
    for key, value in pairs(run) do new[key] = value end
    for key, value in pairs(changes) do new[key] = value end
    return new
end

local function capital(text)
    return (text:gsub("^%l", string.upper))
end

function M.strip_ansi(line)
    return (line:gsub("\27%[[%d;?]*%a", ""))
end

local function phrase(lines)
    local lowered = table.concat(lines, "\n"):lower()
    for _, entry in ipairs(FAILURE_PHRASES) do
        for index = 2, #entry do
            if lowered:find(entry[index], 1, true) then
                return entry[1]
            end
        end
    end
end

function M.plain(text)
    text = text or ""
    return phrase({ text }) or capital(text:match("[^\n]*"))
end

function M.plural(count, word)
    return string.format("%d %s%s", count, word, count == 1 and "" or "s")
end

function M.duration(seconds)
    seconds = math.max(seconds, 0)
    if seconds < 60 then
        return seconds .. " s"
    end
    local minutes, rest = seconds // 60, seconds % 60
    return rest == 0 and (minutes .. " min") or string.format("%d min %d s", minutes, rest)
end

-- Why the install failed, in plain words. Exit codes never reach the user.
function M.failure_reason(u)
    if u.install_error ~= nil then
        return "Couldn't start the update: " .. M.plain(u.install_error)
    elseif EXIT_REASONS[u.install_exit_code] then
        return EXIT_REASONS[u.install_exit_code]
    end
    local lines, error_line = u.install_log or {}, nil
    for _, line in ipairs(lines) do
        error_line = line:match("^error: (.+)") or error_line
    end
    return phrase(lines) or (error_line and capital(error_line))
        or "The update " .. (u.install_exit_code == nil and "was stopped before it finished" or "stopped with an error")
end

-- A failed tool's reason from the lines it printed itself.
function M.tool_reason(code, command, own)
    if code == 126 or code == 127 then
        return command .. (code == 127 and " is not installed" or " couldn't be run")
    end
    local error_line, last
    for index = #own, 1, -1 do
        local line = M.strip_ansi(own[index]):match("^%s*(.-)%s*$")
        error_line = error_line or (line:lower():find("error", 1, true) and line)
        last = last or (line ~= "" and line)
    end
    local raw = error_line or last
    return phrase(own) or (raw and capital(raw:gsub("^[Ee]rror:%s*", ""))) or "Stopped with an error"
end

-- A fresh run; it replaces the last, so `read` starts false. An install already running is adopted.
-- `expected` is the checked list's count until pacman, which refreshes first, reports its own.
function M.start(kind, plan, now, u)
    return {
        kind = kind,
        started_at = now,
        plan = plan,
        expected = kind == "system" and #((u and u.packages) or {}) or 0,
        stage = kind == "system" and "packages" or "tools",
        tool = kind == "tools" and 1 or nil,
        saw_installing = (u and u.installing) == true,
        prev_error = u and u.install_error,
        failures = {},
    }
end

local function finish(run, changes, now)
    local new = copy(run, changes)
    new.stage, new.tool, new.finished_at = nil, nil, now
    return new
end

-- An install push. Pushes coalesce and the capability has no run id, so the end is any of: the run
-- was seen and stopped, it finished after this start, a new error, or nothing at all for `WATCHDOG`.
function M.on_push(run, u, now)
    if run.stage ~= "packages" or u == nil then
        return nil
    elseif u.installing then
        -- An install adopted at start comes before the saved list does.
        local expected = run.expected > 0 and run.expected or #u.packages
        return (not run.saw_installing or expected ~= run.expected)
            and copy(run, { saw_installing = true, expected = expected }) or nil
    end
    local ended = run.saw_installing or (u.install_finished_at or 0) >= run.started_at
        or u.install_error ~= run.prev_error
    -- An install that ended before this shell started ended then, not now.
    now = ended and u.install_finished_at or now
    if not ended and now - run.started_at < M.WATCHDOG then
        return nil
    elseif ended and u.install_error == nil and u.install_exit_code == 0 then
        -- No steps means nothing was installed. An AUR helper runs several transactions and the steps
        -- describe only the last, so the checked list counts too.
        local steps = u.install_total_steps or 0
        local counted = { expected = steps > 0 and math.max(steps, run.expected) or 0 }
        return #run.plan > 0 and copy(run, copy(counted, { stage = "tools", tool = 1 })) or finish(run, counted, now)
    end
    -- A half-upgraded system is the wrong place to rebuild a toolchain against, so no tools run.
    local reason = (ended or u.install_error) and M.failure_reason(u) or "The update did not start"
    return finish(run, { reason = reason }, now)
end

-- `report` is `{ tool, failures, done }` from the tools' log. One stopped early counts only the tools it reached.
function M.tools_progress(run, report, now)
    if run.stage ~= "tools" then
        return nil
    elseif report.done then
        return finish(run, { failures = report.failures, plan = { table.unpack(run.plan, 1, report.tool) } }, now)
    end
    return report.tool ~= run.tool and copy(run, { tool = report.tool }) or nil
end

function M.outcome(run)
    return run.reason and "failed" or (#(run.failures or {}) > 0 and "issues") or "done"
end

-- Newer truth replaces an unread result. A failed one clears only on a clean check after its own
-- recheck, so a check racing the failure does not read it.
function M.check_ended(run, u)
    local outcome = M.outcome(run)
    -- A failed check brings no new list, so after an install the old one stays out of sight.
    local rechecked = u.check_error == nil or outcome == "failed"
    if not run.finished_at or run.read then
        -- Read before its recheck came, or still at the tools.
        return rechecked and not run.rechecked and (run.finished_at or run.stage == "tools")
            and copy(run, { rechecked = true }) or nil
    end
    if (outcome == "done" and #u.packages > 0)
        or (outcome == "failed" and run.rechecked and u.check_error == nil and #u.packages == 0) then
        return copy(run, { rechecked = true, read = true })
    end
    return rechecked and not run.rechecked and copy(run, { rechecked = true }) or nil
end

function M.read(run)
    return run.finished_at and not run.read and copy(run, { read = true }) or nil
end

function M.phase(u, run)
    if u == nil then
        return "loading"
    elseif (run.started_at and not run.finished_at) or u.installing then
        return "running"
    end
    local unread = run.finished_at and not run.read
    if unread and M.outcome(run) ~= "done" then
        return M.outcome(run)
    elseif run.finished_at and run.kind == "system" and not run.reason and not run.rechecked then
        -- The list is still the one from before the install.
        return "done"
    elseif #u.packages > 0 then
        return "pending"
    elseif unread then
        return "done"
    elseif u.checking then
        return "checking"
    end
    return u.check_error and "check_failed" or "idle"
end

-- One meter across packages and tools, indeterminate while pacman reports no steps.
function M.progress(u, run)
    local tools, packages = #(run.plan or {}), run.expected or 0
    if run.stage == "tools" then
        return { done = packages + run.tool - 1, total = packages + tools, count = run.tool .. " of " .. tools }
    end
    local steps, step = (u and u.install_total_steps) or 0, (u and u.install_current_step) or 0
    local count = steps > 0 and (step .. " of " .. steps) or ""
    return { done = math.max(step - 1, 0), total = (steps > 0 and steps or packages) + tools, count = count }
end

-- "24 packages and 7 tools", what a finished run updated; nil when that is nothing or the install failed.
function M.summary(run)
    local parts, tools = {}, #(run.plan or {}) - #(run.failures or {})
    if run.reason then
        return nil
    elseif (run.expected or 0) > 0 then
        parts[#parts + 1] = M.plural(run.expected, "package")
    end
    if tools > 0 then
        parts[#parts + 1] = M.plural(tools, "tool")
    end
    return #parts > 0 and table.concat(parts, " and ") or nil
end

-- Whether a package's new version runs only after a restart.
local RESTART = { systemd = true, glibc = true, ["amd-ucode"] = true, ["intel-ucode"] = true }
function M.needs_restart(name)
    if name:find("%-headers$") or name:find("%-docs$") then
        return false
    end
    return RESTART[name] == true or name:find("^linux") ~= nil or name:find("^nvidia") ~= nil
end

--- How much room a version takes, in digits: a dot is half of one.
function M.wide(text)
    local _, dots = text:gsub("%.", "")
    return #text - dots / 2
end

-- Two versions without the epoch, package release and distro tag they share, so what changed fits a narrow column.
-- Where one is wider than `room` and both would be cut to the same start, each keeps the part that differs.
---@param old string
---@param new string
---@param room? number In `M.wide`'s digits.
function M.short_versions(old, new, room)
    local before, after = old:gsub("%-[%d.]+$", ""), new:gsub("%-[%d.]+$", "")
    if before == after then
        before, after = old, new
    else
        for _, shared in ipairs({ "^%d+:", "[.+-]%a[%w]*$" }) do
            if before:match(shared) and before:match(shared) == after:match(shared) then
                before, after = before:gsub(shared, ""), after:gsub(shared, "")
            end
        end
    end
    if not room or math.max(M.wide(before), M.wide(after)) <= room then
        return before, after
    end
    -- Where the first part that differs starts, and the part before it.
    local from, back, same = 1, 1, 0
    while same < #before and before:byte(same + 1) == after:byte(same + 1) do
        same = same + 1
        if before:find("^[.+_-]", same) then from, back = same + 1, from end
    end
    if same < room - 2 then
        return before, after
    end
    local PART = "^[^.+_-]*"
    if before:match(PART, from) == after:match(PART, from) then PART = PART .. "[.+_-]?[^.+_-]*" end
    local function tail(text)
        local part = text:match(PART, from)
        local both = text:sub(back, from - 1) .. part
        return "…" .. (1 + M.wide(both) <= room and both or part:sub(1 - math.floor(room)))
    end
    return tail(before), tail(after)
end

-- A download, in the units a person's data plan uses.
function M.size(bytes)
    if not bytes or bytes <= 0 then
        return ""
    end
    return bytes < 1e6 and "1 MB" or bytes < 1e9 and string.format("%.0f MB", bytes / 1e6)
        or string.format("%.1f GB", bytes / 1e9)
end

function M.took(run)
    return M.duration((run.finished_at or 0) - (run.started_at or 0))
end

-- The bar and toast copy, and `hero`, the panel's `{ number?, title, detail }`. `ctx` is
-- `{ now, pacnew, polkit, tools }`, `tools` the count a run would take; `glyph` keys `config/icons.lua`.
function M.look(phase, u, run, ctx)
    local look = { glyph = "check_circle", tone = "dim", title = "Up to date", detail = "", warning = "", download = "" }
    local extras, hero = {}, {}
    local checked = u and u.last_successful_check
    local checked_text = checked and ("Checked " .. util.ago(checked, ctx.now)) or "Not checked yet"
    -- Where the last check is not the news.
    local last_checked = checked and "Last checked " .. util.ago(checked, ctx.now)
    if phase == "loading" then
        look.title = "Waiting for the updater"
    elseif phase == "running" then
        local progress, package = M.progress(u, run), u.install_current_package or ""
        local tools, known = run.stage == "tools", progress.count ~= ""
        local total = tools and #run.plan or known and u.install_total_steps or run.expected or 0
        look.glyph, look.tone, look.title = "updating", "accent", "Updating now"
        hero.detail = tools and ("Updating " .. run.plan[run.tool]) or ctx.polkit and "Waiting for your password"
            or known and package ~= "" and ("Installing " .. package) or "Downloading and checking"
        if total > 0 then
            hero.number = tostring(tools and run.tool - 1 or known and progress.done or 0)
            hero.title = string.format("of %d %s", total, tools and "tools updated" or "installed")
            look.detail = hero.number .. " " .. hero.title
        end
        extras = { hero.detail, not known and "Started " .. util.ago(run.started_at or ctx.now, ctx.now) or nil }
    elseif phase == "failed" then
        look.glyph, look.tone, look.title, look.detail = "update_err", "red", "Update failed", run.reason
    elseif phase == "issues" then
        local summary = M.summary(run)
        look.glyph, look.tone = "warning", "peach"
        look.title = M.plural(#run.failures, "tool") .. " failed"
        look.detail = summary and (summary .. " updated in " .. M.took(run)) or "Nothing was updated"
    elseif phase == "done" then
        local summary = M.summary(run)
        look.tone, look.title = "green", summary and "Updated" or "Already up to date"
        look.detail = summary and (summary .. " in " .. M.took(run)) or ""
    elseif phase == "pending" then
        local size = 0
        for _, package in ipairs(u.packages) do
            size = size + (package.download_size or 0)
        end
        -- A check in flight is the refresh control's spin, not news about the list.
        look.glyph, look.tone = "updates", "accent"
        look.title = M.plural(#u.packages, "update")
        look.detail = (ctx.tools or 0) > 0 and ("Plus " .. M.plural(ctx.tools, "developer tool")) or checked_text
        look.download = size > 0 and (M.size(size) .. " to download") or ""
        hero.number, hero.title = tostring(#u.packages), "ready to install"
        if u.check_error then
            look.warning = string.format("%s. This list is from %s.", M.plain(u.check_error),
                checked and util.ago(checked, ctx.now) or "an earlier check")
        end
    elseif phase == "checking" then
        look.glyph, look.tone, look.title = "checking", "accent", "Checking"
        look.detail = last_checked or ""
    elseif phase == "check_failed" then
        look.glyph, look.tone, look.title, look.warning = "update_err", "peach", "Couldn't check", M.plain(u.check_error)
        look.detail = last_checked or checked_text
    else
        look.detail = checked_text
    end
    if look.warning == "" and (phase == "idle" or phase == "pending") and u.aur_error then
        look.warning = "AUR packages not checked. " .. util.sentence(M.plain(u.aur_error))
        look.glyph = phase == "idle" and "warning" or look.glyph
    end
    if look.warning ~= "" then
        look.tone = "peach"
    end
    hero.title, hero.detail = hero.title or look.title, hero.detail or look.detail
    -- In the bar, whose dot says a restart is due, that and unmerged files outrank a plain "Up to date" or "Updated".
    local quiet = phase == "idle" or phase == "done"
    local restart = u and u.reboot_required and phase ~= "running"
    if (phase == "failed" or phase == "issues") and u and #u.packages > 0 then
        extras[1] = M.plural(#u.packages, "update") .. " waiting"
    end
    if restart and quiet then
        look.glyph, look.tone, look.title, look.detail = "check_circle", "green", "Updated", "Restart to finish"
        hero.title = "Updated"
    elseif restart then
        extras[#extras + 1] = "Restart to finish the last update"
    end
    if ctx.pacnew > 0 and phase ~= "running" then
        local files = M.plural(ctx.pacnew, "config file") .. " to merge"
        if phase == "idle" and not restart and look.warning == "" then
            look.glyph, look.tone, look.title = "warning", "peach", files
        else
            extras[#extras + 1] = files
        end
    end
    look.extras, look.hero = extras, hero
    return look
end

return M

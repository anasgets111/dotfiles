-- The update service around `mantle.updates`: the run record and its effects, toasts and persistence.
-- `lib/update_model.lua` holds the rules and `lib/dev_tools.lua` runs the developer tools; the panel and
-- the bar glyph draw `phase` and `look`.
local util = require("lib.util")
local store = require("lib.store")
local ui = require("lib.ui_state")
local disclosure = require("lib.disclosure")
local theme = require("config.theme")
local icons = require("config.icons")
local actions = require("lib.actions")
local tools = require("lib.dev_tools")
local model = require("lib.update_model")

local KIND = "updates"
local APP = "System Updates"
-- Hourly, since each check is a real `-Sy` against a mirror.
local CHECK_INTERVAL = 3600
local TONE = { dim = theme.DIM, accent = theme.ACCENT, green = theme.GREEN, peach = theme.PEACH, red = theme.RED }
local CHECK_FAILED = "Couldn't check for updates"

local panel_showing = ui.panel_showing(KIND)

-- The current or last run; see `lib/update_model.lua`.
local run = state("updates_run", {})
-- `.pacnew` and `.pacsave` files waiting for a merge, found on disk: they outlive the run that made them.
local pacnew = state("updates_pacnew", {})
-- Seconds until the restart; 0 while none is coming.
local RESTART_SECONDS = 10
local restart_left = disclosure.state("updates_restart_left", 0)
local restart_due = mantle.updates:map(function(updates) return updates.reboot_required end, false)
-- The developer tools a run would take.
local runnable = computed({ store.updates_dev_tools, tools.present }, tools.runnable)

local polkit = mantle.polkit:map(function(agent) return agent.active end, false)

local function look_of(phase, updates, current, at, files, agent, names)
    local look = model.look(phase, updates, current, { now = at * 60, pacnew = #files, polkit = agent, tools = #names })
    look.icon, look.color = icons[look.glyph], TONE[look.tone]
    return look
end

local phase = computed({ mantle.updates, run }, model.phase, "loading")
local look = computed({ phase, mantle.updates, run, util.minute, pacnew, polkit, runnable }, look_of,
    look_of("loading", nil, {}, 0, {}, false, {}))

local function is_busy(updates, current)
    return updates.checking or model.phase(updates, current) == "running"
end
local busy = computed({ mantle.updates, run }, is_busy, true)

-- Pacman's output unless the run was tools only, then the tools'.
local log_lines = computed({ mantle.updates, run, tools.log }, function(updates, current, lines)
    local all = current.kind ~= "tools" and util.concat(updates.install_log or {}, lines) or lines
    -- An AUR helper colours its lines for a terminal.
    return util.map(all, model.strip_ansi)
end, {})

local function dismiss_toasts(summary)
    local notifications = mantle.notifications:get()
    for _, notification in ipairs((notifications and notifications.feed) or {}) do
        if notification.app_name == APP and (summary == nil or notification.summary == summary) then
            mantle.notifications:dismiss(notification.id)
        end
    end
end

-- All but Later open the panel, and only Restart does more there.
local ACTIONS = { show = "Show", restart = "Restart", later = "Later" }

-- One slot: replaces any earlier toast. Skipped while the panel is open, which already shows it.
local function toast(urgency, title, body, keys)
    if panel_showing:get() then
        return
    end
    dismiss_toasts()
    local updates = mantle.updates:get()
    if updates and updates.reboot_required and keys[1] ~= "restart" then
        body = body .. "\nRestart to finish updating."
    end
    local args = { "-u", urgency, "-a", APP, "-i", "system-software-update" }
    for _, key in ipairs(keys) do
        args[#args + 1], args[#args + 2] = "-A", key .. "=" .. ACTIONS[key]
    end
    process.detach("notify-send", util.concat(args, { title, body }))
end

-- The files Merge configs' `pacdiff` would merge, from pacman's database.
local function scan_pacnew()
    util.lines("pacdiff", { "--output", "--nocolor" }, function(found)
        table.sort(found)
        pacnew:set(found)
    end)
end

-- Merge configs calls it when `pacdiff` ends.
action("updates.scan_pacnew", scan_pacnew)

-- A toast never carries the `.pacnew` count, so it need not wait for the rescan.
local function finished(current)
    scan_pacnew()
    tools.probe()
    local outcome, updates = model.outcome(current), mantle.updates:get()
    local look = look_of(outcome, updates, current, 0, {}, false, {})
    local restart = outcome == "done" and updates and updates.reboot_required
    if updates and updates.install_finished_at then
        store:set("updates_announced", updates.install_finished_at)
    end
    toast(outcome == "failed" and "critical" or "normal", restart and "Updated, restart to finish" or look.hero.title,
        look.hero.detail, restart and { "restart", "later" } or { "show" })
end

-- The engine drops a check asked for during another, whose list may predate the install.
local recheck = false

local advance

-- Once a second while the tools run.
local function follow_tools()
    local current = run:get()
    if current.stage ~= "tools" then return end
    tools.read(current.plan, current.started_at, function(report)
        if report then advance(model.tools_progress(run:get(), report, os.time())) end
        if not (report and report.done) then timer(1000, follow_tools) end
    end)
end

function advance(new)
    if new == nil then
        return
    end
    local old = run:get()
    run:set(new)
    -- `packages` is stale after any install, failed or not; the capability does not recheck.
    if old.stage == "packages" and new.stage ~= "packages" then
        recheck = mantle.updates:get().checking
        mantle.updates:check()
    end
    if new.finished_at and not old.finished_at then
        finished(new)
    elseif new.stage == "tools" and old.stage ~= "tools" then
        tools.start(new.plan, new.started_at)
        -- By then the engine has said that it runs.
        timer(1000, follow_tools)
    end
end

local function reconcile()
    advance(model.on_push(run:get(), mantle.updates:get(), os.time()))
end

local function begin(kind, names)
    local updates = mantle.updates:get()
    if updates == nil or is_busy(updates, run:get()) or (kind == "tools" and #names == 0) then
        return
    end
    tools.clear_log()
    dismiss_toasts()
    advance(model.start(kind, names, os.time(), updates))
    if kind == "system" then
        mantle.updates:install()
        timer(model.WATCHDOG * 1000, reconcile)
    end
end

-- Everything pending, then the ticked tools. A failed install reruns even with nothing pending.
local function install()
    local updates = mantle.updates:get()
    local names = runnable:get()
    local system = updates and (#updates.packages > 0 or model.phase(updates, run:get()) == "failed")
    begin(system and "system" or "tools", names)
end

local function retry_tools()
    local only = {}
    for _, failure in ipairs(run:get().failures or {}) do
        only[failure.name] = true
    end
    begin("tools", tools.runnable({}, tools.present:get(), only))
end

local function dismiss()
    advance(model.read(run:get()))
    ui.close_panel()
end

local function open() ui.open_from_bar(KIND) end

---@type TimerHandle?
local restart_timer = nil
-- Runs while a second click may still be the end of a double click, which is not an answer.
---@type TimerHandle?
local click_guard = nil
local cancelled_at = -1
-- A reload drops the timer but keeps the number.
if restart_left:get() > 0 then
    restart_left:set(0)
end

local function stop_restart()
    if restart_timer then restart_timer:cancel() end
    if click_guard then click_guard:cancel() end
    restart_timer, click_guard = nil, nil
end

local function cancel_restart()
    if restart_left:get() > 0 then cancelled_at = mantle.clock:now() end
    stop_restart()
    restart_left:set(0)
end

-- The only way to the restart, so nothing restarts the PC out of sight or in the middle of an update.
local function can_restart()
    local lock = mantle.lock:get()
    return restart_due:get() and panel_showing:get() and restart_left:get() > 0 and phase:get() ~= "running"
        and not (lock and lock.active)
end

local function restart_now()
    if click_guard then
        return
    elseif can_restart() then
        local power = require("lib.power") -- It requires this file.
        power.run("restart", function(problem)
            if not problem then return end
            power.refused:set(problem)
            ui.open_from_bar("power")
        end)
    end
    cancel_restart()
end

-- Opens the panel and counts down there. The button comes back under the pointer that pressed Cancel, so a
-- double click there must not press it.
local function arm_restart()
    if phase:get() == "running" or not restart_due:get() or mantle.clock:now() - cancelled_at < 0.6 then
        return
    end
    open()
    stop_restart()
    click_guard = timer(600, function() click_guard = nil end)
    restart_left:set(RESTART_SECONDS)
    restart_timer = interval(1000, function()
        if not can_restart() then
            cancel_restart()
        elseif restart_left:get() == 1 then
            restart_now()
        else
            restart_left:set(restart_left:get() - 1)
        end
    end)
end

local function notification_action(notification, key)
    if notification.app_name ~= APP or ACTIONS[key] == nil then
        return false
    end
    mantle.notifications:dismiss(notification.id)
    if key == "restart" then
        arm_restart()
    elseif key == "show" then
        open()
    end
    return true
end

-- The AUR switch, which checks again. Ignored while `busy`, whose check would drop that one.
local function set_aur(on)
    if busy:get() then
        return
    end
    store:set("updates_aur", on)
    mantle.updates:configure({ interval = CHECK_INTERVAL, aur = on })
    mantle.updates:check()
end

-- A developer tool's switch. A run reads them as it starts, so they hold still until it ends.
local function set_tool(name, on)
    if phase:get() ~= "running" then
        store:set("updates_dev_tools", util.with(store.updates_dev_tools:get(), name, on))
    end
end

-- Opening rescans `.pacnew`, since a merge outside the panel, or in a terminal closed early, reports
-- nothing. Closing reads a done or issues result after the exit tween, unless the panel opened again
-- meanwhile.
panel_showing:on_change(function(showing)
    if showing then
        dismiss_toasts()
        return scan_pacnew()
    end
    stop_restart()
    timer(theme.animation_ms, function()
        if panel_showing:get() then
            return
        end
        cancel_restart()
        local current = run:get()
        if model.outcome(current) ~= "failed" then
            advance(model.read(current))
        end
    end)
end)

-- Updates stay dormant until configured; the stored answer lets a restart within the hour skip the check.
mantle.storage:on_change(function(_, previous)
    if previous == nil then
        mantle.updates:configure({
            interval = CHECK_INTERVAL,
            checked_at = store.updates_checked_at:get(),
            packages = store.updates_packages:get(),
            aur = store.updates_aur:get(),
        })
    end
end)

-- Announces names not announced before, even across a restart.
local function announce(updates)
    local names = util.map(updates.packages, function(package) return package.name end)
    table.sort(names)
    local seen = {}
    for name in store.updates_notified:get():gmatch("[^\n]+") do
        seen[name] = true
    end
    store:set("updates_notified", table.concat(names, "\n"))
    local fresh = 0
    for _, name in ipairs(names) do
        if not seen[name] then
            fresh = fresh + 1
        end
    end
    if #names == 0 then
        dismiss_toasts("Updates available")
    elseif fresh > 0 then
        toast("normal", "Updates available", fresh == #names and model.plural(fresh, "package")
            or string.format("%d new, %d in all", fresh, #names), { "show" })
    end
end

mantle.updates:on_change(function(updates, previous)
    if updates == nil then
        return
    end
    -- Compare with the store, not the previous push: the first push after a restart carries the seed.
    if updates.last_successful_check and updates.last_successful_check ~= store.updates_checked_at:get() then
        store:set("updates_checked_at", updates.last_successful_check)
        store:set("updates_packages", updates.packages)
    end
    local current = run:get()
    -- An install this evaluation did not start: one running, or one that ended while no shell ran: after the
    -- last check and not announced. A check time also means the store has loaded.
    local ended, checked = updates.install_finished_at, updates.last_successful_check
    local missed = current.started_at == nil and ended and checked and ended > checked
        and ended ~= store.updates_announced:get()
    if missed or updates.installing and (current.started_at == nil or current.finished_at) then
        advance(model.start("system", {}, updates.install_started_at or ended or os.time(), updates))
    end
    reconcile()
    local failures = updates.consecutive_check_failures or 0
    if failures > 0 and failures % 5 == 0 and previous and previous.consecutive_check_failures ~= failures then
        toast("normal", CHECK_FAILED, model.plain(updates.check_error) .. ". "
            .. model.plural(failures, "failed check") .. " in a row", { "show" })
    end
    if previous and previous.checking and not updates.checking then
        if recheck then
            recheck = false
            return mantle.updates:check()
        end
        if updates.check_error == nil then
            dismiss_toasts(CHECK_FAILED)
        end
        advance(model.check_ended(run:get(), updates))
        announce(updates)
    end
end)

actions.add {
    id = "updates",
    name = "Check for updates",
    icon = icons.updates,
    group = "System",
    at = 1,
    words = "update, updates, upgrade",
    visible = mantle.updates:map(function(updates) return updates.package_manager ~= nil end, false),
    value = computed({ phase, mantle.updates }, function(now, updates)
        return now == "running" and "Updating" or updates.checking and "Checking"
            or updates.check_error and "Couldn't check" or #updates.packages > 0 and #updates.packages .. " waiting"
            or updates.last_successful_check and "Up to date" or "Not checked yet"
    end, ""),
    run = function()
        if phase:get() ~= "running" then mantle.updates:check() end
        open()
    end,
}

tools.probe()
scan_pacnew()
reconcile()
-- A run goes on through a reload.
follow_tools()

return {
    KIND = KIND,
    run = run,
    pacnew = pacnew,
    restart_due = restart_due,
    restart_left = restart_left,
    RESTART_SECONDS = RESTART_SECONDS,
    arm_restart = arm_restart,
    restart_now = restart_now,
    cancel_restart = cancel_restart,
    runnable = runnable,
    set_aur = set_aur,
    set_tool = set_tool,
    open = open,
    phase = phase,
    look = look,
    busy = busy,
    progress = computed({ mantle.updates, run }, model.progress, model.progress(nil, {})),
    log_lines = log_lines,
    install = install,
    update_tools = function() begin("tools", runnable:get()) end,
    retry_tools = retry_tools,
    dismiss = dismiss,
    notification_action = notification_action,
}

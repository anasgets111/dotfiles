-- The update service around `mantle.updates`: the run record and its effects, toasts and persistence.
-- `lib/update_model.lua` holds the rules and `lib/dev_tools.lua` runs the developer tools; the panel and
-- the bar glyph draw `view` and `look`.
local util = require("lib.util")
local store = require("lib.store")
local ui = require("lib.ui_state")
local disclosure = require("lib.disclosure")
local theme = require("config.theme")
local icons = require("config.icons")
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
local restart_asked = disclosure.state("updates_restart_asked", false)

local polkit = mantle.polkit:map(function(agent) return agent.active end, false)

local function look_of(phase, updates, current, at, files, agent)
    local look = model.look(phase, updates, current,
        { now = at * 60, pacnew = #files, polkit = agent, bytes = util.bytes })
    look.icon, look.color = icons[look.glyph], TONE[look.tone]
    return look
end

local phase = computed({ mantle.updates, run }, model.phase, "loading")
local look = computed({ phase, mantle.updates, run, util.minute, pacnew, polkit }, look_of,
    look_of("loading", nil, {}, 0, {}, false))

local function is_busy(updates, current)
    return updates.checking or model.phase(updates, current) == "running"
end
local busy = computed({ mantle.updates, run }, is_busy, true)

-- Pacman's output unless the run was tools only, then the tools'.
local log_lines = computed({ mantle.updates, run, tools.log }, function(updates, current, lines)
    return current.kind ~= "tools" and util.concat(updates.install_log or {}, lines) or lines
end, {})

local function dismiss_toasts(summary)
    local notifications = mantle.notifications:get()
    for _, notification in ipairs((notifications and notifications.feed) or {}) do
        if notification.app_name == APP and (summary == nil or notification.summary == summary) then
            mantle.notifications:dismiss(notification.id)
        end
    end
end

-- Each opens the panel; no toast starts work.
local ACTIONS = { review = "Review updates", details = "Show details", restart = "Restart…" }

-- One slot: replaces any earlier toast. Skipped while the panel is open, which already shows it.
local function toast(urgency, title, body, keys)
    if panel_showing:get() then
        return
    end
    dismiss_toasts()
    local updates = mantle.updates:get()
    if updates and updates.reboot_required and title ~= "Restart to finish updating" then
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
    local look = look_of(outcome, updates, current, 0, {}, false)
    local restart = outcome == "done" and updates and updates.reboot_required
    toast(outcome == "failed" and "critical" or "normal", look.title, look.detail,
        restart and { "details", "restart" } or { "details" })
end

-- The engine drops a check asked for during another, whose list may predate the install.
local recheck = false

local function advance(new)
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
    elseif new.stage == "tools" and (new.started_at ~= old.started_at or new.tool ~= old.tool) then
        tools.run(new.plan[new.tool], function(code, reason)
            advance(model.tool_exit(run:get(), new.started_at, new.tool, code, reason, os.time()))
        end)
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
    local names = tools.runnable(store.updates_dev_tools:get(), tools.present:get())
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

local function notification_action(notification, key)
    if notification.app_name ~= APP or ACTIONS[key] == nil then
        return false
    end
    mantle.notifications:dismiss(notification.id)
    -- A popup is on no bar, so `pointer_output` may name another screen: open on every one. A card in
    -- the history panel is already on the right one.
    if not ui.panel_open:get() then
        ui.pointer_output:set("")
    end
    ui.open_panel(KIND, hover_rect(KIND):get())
    -- After the open, which resets disclosures.
    restart_asked:set(key == "restart")
    return true
end

-- Opening rescans `.pacnew`, since a merge outside the panel, or in a terminal closed early, reports
-- nothing. Closing reads a done or issues result after the exit tween, unless the panel opened again
-- meanwhile.
panel_showing:on_change(function(showing)
    if showing then
        dismiss_toasts()
        return scan_pacnew()
    end
    timer(theme.animation_ms, function()
        local current = run:get()
        if not panel_showing:get() and model.outcome(current) ~= "failed" then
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
            or string.format("%d new · %d in all", fresh, #names), { "review" })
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
    -- An install this evaluation did not start, after the Renderer lost `run`.
    if updates.installing and (current.started_at == nil or current.finished_at) then
        advance(model.start("system", {}, os.time(), updates))
    end
    reconcile()
    local failures = updates.consecutive_check_failures or 0
    if failures > 0 and failures % 5 == 0 and previous and previous.consecutive_check_failures ~= failures then
        toast("normal", CHECK_FAILED, model.plain(updates.check_error) .. " · "
            .. model.plural(failures, "failed check") .. " in a row", { "details" })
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

tools.probe()
scan_pacnew()
reconcile()

return {
    KIND = KIND,
    CHECK_INTERVAL = CHECK_INTERVAL,
    run = run,
    pacnew = pacnew,
    restart_asked = restart_asked,
    phase = phase,
    view = phase:map(function(name) return model.VIEW[name] or "idle" end),
    look = look,
    busy = busy,
    progress = computed({ mantle.updates, run }, model.progress, model.progress(nil, {})),
    log_lines = log_lines,
    install = install,
    update_tools = function(names) begin("tools", names) end,
    retry_tools = retry_tools,
    dismiss = dismiss,
    notification_action = notification_action,
}

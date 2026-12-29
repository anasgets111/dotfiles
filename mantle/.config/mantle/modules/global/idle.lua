-- Runs the stages of `lib/idle.lua`, whose header explains holds, on one threshold and the `mantle.clock` tick.
local idle = require("lib.idle")
local util = require("lib.util")

local ACTIONS = {
    dpms = function()
        idle.power_screens(false)
    end,
    -- No "already locked?" guard: `idle.armed` cannot return this stage while locked, its `done`
    -- predicate.
    lock = function()
        mantle.lock:lock()
    end,
    suspend = function()
        idle.slept:set(mantle.clock:now())
        process.detach("systemctl", { "suspend" })
    end,
}

-- Register once at top level. A registration inside a repeated callback duplicates it permanently.
mantle.idle:register_threshold(idle.TICK, function()
    -- Back-date by the threshold so "idle 0:42" means since the last keystroke, not the push.
    idle.since:set(mantle.clock:now() - idle.TICK)
end, function(cause)
    -- Input wakes displays. Other resumes stop the countdown without powering on.
    if cause == "input" then
        idle.power_screens(true)
    end
    idle.since:set(0)
    idle.stamp:set({})
end)

-- Once a second, on the tick the bar clock already uses. Not a scheduler: find the stage armed
-- *now*, stamp it, fire after its delay, and clear every other stamp. Recomputing each second
-- is also what makes unlock re-arm the lock stage with no unlock watcher.
mantle.clock:on_change(function(system)
    local since = idle.since:get()
    if since == 0 then
        return
    end
    if not idle.enabled:get() or idle.sleep_held:get() then
        -- Clear on the way out: disabling automation or a sleep hold mid-countdown must not leave
        -- a stamp that makes resuming pick up from where it stopped rather than from now.
        idle.stamp:set({})
        return
    end
    local profile = idle.active_profile:get()
    local armed = idle.armed(idle.schedule:get(), system.monotonic)

    -- Re-stamp the armed stage when the profile changes. Its stamp was taken against the other
    -- profile's timeout, so unplugging at 250s idle with a 180s battery lock fired in the same
    -- tick, with no countdown and nothing on screen first.
    local stamp = idle.stamp:get()
    if not armed then
        stamp = {}
    elseif stamp.key ~= armed.key or stamp.profile ~= profile then
        stamp = { key = armed.key, profile = profile, at = system.monotonic }
    end

    -- Firing starts the delay over. A stage is walked past next tick; `suspend` arms again after the others,
    -- so a machine that woke without input, or was refused sleep, tries again. `monotonic` stops asleep.
    local due = armed and idle.left(armed, stamp.at, system.monotonic) <= 0
    idle.stamp:set(due and util.with(stamp, "at", system.monotonic) or stamp)
    if armed and due then
        ACTIONS[armed.key]()
    end
end)

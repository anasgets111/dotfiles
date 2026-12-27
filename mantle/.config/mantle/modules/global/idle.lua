-- Three idle stages driven by one threshold and the `mantle.clock` tick. Timeouts are editable
-- numbers in `lib/idle.lua`.
--
-- Idle holds need no check here: the Supervisor resumes announced idle thresholds when one begins
-- and suppresses new idle callbacks until release, so `idle.since` stops the stage clock. Logind
-- `sleep` block holds do not stop idle thresholds, so the tick clears and skips stages while
-- `idle.sleep_held` is true.
local idle = require("lib.idle")
local store = require("lib.store")

-- The engine starts a capability at its first read; one in the blanking stage itself would find `nil`.
local outputs = mantle.outputs
outputs:get()

-- The keyboard light before the screens went dark, for the wake; `state`, so a reload in between keeps it.
local backlight = state("idle_keyboard_backlight", 100)

-- Display power and keyboard backlight move together: a lit keyboard under a dark screen means
-- blanking stopped halfway.
local function set_displays_powered(powered)
    if idle.blanked:get() == (not powered) then
        return
    end
    -- `idle.blanked` is the `dpms` stage's `done` predicate. Setting it on a no-op arms lock and
    -- then suspend over a lit screen, and nothing retries until the next input.
    if outputs:get() == nil then
        log.warn("no screen list yet; screens left as they are")
        return
    end
    outputs:power_all(powered)
    idle.blanked:set(not powered)
    if not powered then
        local keyboard = mantle.keyboard:get()
        backlight:set(keyboard and keyboard.backlight_percent or 100)
    end
    mantle.keyboard:set_backlight(powered and backlight:get() or 0)
end

local ACTIONS = {
    dpms = function()
        set_displays_powered(false)
    end,
    -- No "already locked?" guard: `idle.armed` cannot return this stage while locked, its `done`
    -- predicate.
    lock = function()
        mantle.lock:lock()
    end,
    suspend = function()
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
        set_displays_powered(true)
    end
    idle.since:set(0)
    idle.armed_at:set({})
    idle.fired_at:set({})
end)

-- Once a second, on the tick the bar clock already uses. Not a scheduler: find the stage armed
-- *now*, stamp it once, fire after its delay, and clear every other stamp. Recomputing each second
-- is also what makes unlock re-arm the lock stage with no unlock watcher.
mantle.clock:on_change(function(system)
    local since = idle.since:get()
    if since == 0 then
        return
    end
    local settings = idle.read(store.idle:get())
    if not settings.enabled or idle.sleep_held(settings, mantle.idle:get()) then
        -- Clear on the way out: disabling automation or a sleep hold mid-countdown must not leave
        -- a stamp that makes resuming pick up from where it stopped rather than from now.
        if next(idle.armed_at:get()) ~= nil or next(idle.fired_at:get()) ~= nil then
            idle.armed_at:set({})
            idle.fired_at:set({})
        end
        return
    end
    local profile = idle.profile_of(mantle.power:get())
    local plan = idle.plan(settings, profile)
    local armed = idle.armed(plan)

    -- Re-stamp the armed stage when the profile changes. Its stamp was taken against the other
    -- profile's timeout, so unplugging at 250s idle with a 180s battery lock fired in the same
    -- tick, with no countdown and nothing on screen first.
    local switched = idle.armed_profile:get() ~= profile
    idle.armed_profile:set(profile)

    -- Rebuild without mutating a value under an unfinished resolve. At most one key survives.
    local stamps = (not switched and idle.armed_at:get()) or {}
    local next_stamps = {}
    if armed then
        -- Use the later of "when this armed" and "when the seat went idle"; active time must not
        -- count toward the stage.
        next_stamps[armed.key] = stamps[armed.key] or math.max(system.monotonic, since)
    end
    idle.armed_at:set(next_stamps)

    if armed and system.monotonic - next_stamps[armed.key] >= armed.delay then
        -- Fire once per arming. A stage with `done` is walked past next tick; a terminal stage
        -- stays armed after acting and would otherwise fire every second.
        if idle.fired_at:get()[armed.key] ~= next_stamps[armed.key] then
            idle.fired_at:set({ [armed.key] = next_stamps[armed.key] })
            ACTIONS[armed.key]()
        end
    end
end)

-- Non-button changes to "is something holding this awake". The button uses `idle.set_manual`;
-- a settings change drops the capture hold mid-call.
mantle.privacy:on_change(idle.sync_inhibit)
store.idle:on_change(idle.sync_inhibit)

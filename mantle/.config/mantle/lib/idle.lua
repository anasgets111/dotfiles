-- Idle settings, stages and inhibitor state. Loading this module fires no idle actions;
-- `modules/global/idle.lua` runs the clock, stamps each arming and fires the stages.
--
-- One one-second threshold counted on `mantle.clock`'s `monotonic`, not one per stage: the
-- "Lock in 0:42" countdown needs the tick anyway, and a stage arms when its predecessor reports `done`
-- rather than at a fixed second. If those pushes stop, stages stop too.
--
-- A hold resumes announced idle thresholds and suppresses new idle callbacks, so stages need no
-- guard. Input resumes still arrive to wake a dark display. This covers ours, a player's
-- `org.freedesktop.ScreenSaver` hold and `systemd-inhibit --what=idle`. A logind `sleep` block
-- hold does not stop idle thresholds, so `modules/global/idle.lua` checks `idle.sleep_held` on
-- each tick.
--
-- ponytail: the threshold reports idle one second after the last input, which `idle_since` subtracts
-- back out; `ext-idle-notifier-v1` has no "how long idle" call to do better.
local util = require("lib.util")
local store = require("lib.store")
local recorder = require("lib.screen_recording")
local icons = require("config.icons")

local idle = {}

-- Seconds between two tries at sleep. One refused, or a wake with nobody there, must not repeat at once.
local RETRY = 300

-- One registration; this threshold handles both display wake and counting.
idle.TICK = 1

-- In firing order where two share a time. `done` says the next stage may arm; sleep has none and only has to be tried.
local STAGES = {
    {
        key = "dpms",
        title = "Turn off displays",
        icon = icons.display,
        done = function()
            return idle.blanked:get()
        end,
    },
    {
        key = "lock",
        title = "Lock screen",
        icon = icons.lock,
        -- Unlocking makes it false and disarms every following stage.
        done = function()
            local lock = mantle.lock:get()
            return lock ~= nil and lock.active
        end,
    },
    -- No `done`: `idle.armed` goes by the last try.
    { key = "suspend", title = "Suspend", icon = icons.sleep },
}

--- @param key string
--- @return table?
local function stage_of(key)
    return util.find(STAGES, function(stage) return stage.key == key end)
end

-- Seconds since the last input at which each stage fires, `0` for never. `lib/store.lua` seeds `idle = {}`, so
-- these are the only defaults. `enabled` defaults false: true could blank a screen while its owner reads.
local DEFAULTS = {
    ac = { dpms = 300, lock = 900, suspend = 0 },
    battery = { dpms = 120, lock = 300, suspend = 900 },
}

-- A file from when the profiles shared one `order` and each stage counted from the one before it.
local function from_steps(held, order)
    local out, total = {}, 0
    for _, key in ipairs(type(order) == "table" and order or { "dpms", "lock", "suspend" }) do
        local on = held[key .. "_on"] == true
        total = total + (on and tonumber(held[key .. "_sec"]) or 0)
        out[key] = on and total or 0
    end
    return out
end

--- Fill every missing key: `persistent_table` seeds only the top-level `idle`.
--- @param stored table? `store.idle`'s payload
--- @return table
function idle.read(stored)
    stored = type(stored) == "table" and stored or {}
    ---@type table<string, any>
    local out = {
        enabled = stored.enabled == true,
        privacy_auto_inhibit = stored.privacy_auto_inhibit ~= false,
        sleep_holds_keep_awake = stored.sleep_holds_keep_awake ~= false,
    }
    for name, fallback in pairs(DEFAULTS) do
        local held = type(stored[name]) == "table" and stored[name] or {}
        held = held.dpms_sec and from_steps(held, stored.order) or held
        local profile = {}
        for key, default in pairs(fallback) do
            profile[key] = math.max(0, tonumber(held[key]) or default)
        end
        out[name] = profile
    end
    return out
end

idle.settings = store.idle:map(idle.read)

--- One `store:set` of the whole table.
--- @param patch table
function idle.write(patch)
    local current = idle.read(store.idle:get())
    for key, value in pairs(patch) do
        current[key] = value
    end
    store:set("idle", current)
end

--- @param profile "ac"|"battery"
--- @param key string
--- @param sec integer `0` for never.
function idle.set_time(profile, key, sec)
    idle.write({ [profile] = util.with(idle.read(store.idle:get())[profile], key, sec) })
end

--- "30 s", "5 min", "3 min 30 s", "2 h" or "Never".
--- @param sec integer
--- @return string
function idle.words(sec)
    if sec <= 0 then
        return "Never"
    end
    sec = math.floor(sec)
    local parts = {}
    for _, unit in ipairs({ { sec // 3600, "h" }, { sec % 3600 // 60, "min" }, { sec % 60, "s" } }) do
        if unit[1] > 0 then
            parts[#parts + 1] = unit[1] .. " " .. unit[2]
        end
    end
    return table.concat(parts, " ")
end

--- Clock duration for a countdown: `"0:42"`, `"14:03"`.
--- @param sec integer
--- @return string
function idle.clock(sec)
    sec = math.max(0, math.ceil(sec))
    return string.format("%d:%02d", sec // 60, sec % 60)
end

-- Named `state()` throughout: registry entries survive a reload, so an edit cannot forget a manual
-- hold or leak its inhibitor.

--- The `mantle.clock:now()` reading when the seat went idle, or `0` while awake. It and the
--- clock's epoch survive a reload together, and a Supervisor restart rebuilds both.
idle.since = state("idle_since", 0)

--- The armed stage as `{ key, profile, at }`, `at` in `mantle.clock:now()`; empty while none is. The
--- stamp makes delay relative, and clearing it makes unlock undo the sequence.
idle.stamp = state("idle_stamp", {})

--- When sleep was last asked for, on the same clock.
idle.slept = state("idle_slept", -RETRY)

--- Whether the displays are off because `modules/global/idle.lua` turned them off.
idle.blanked = state("idle_blanked", false)

--- The bar button's own hold.
idle.manual = state("idle_manual", false)

--- Whether a logind inhibitor is out in our name. Not derived from [`idle.reasons`]: the calls are
--- counted, and a wrong count leaks one.
local holding = state("idle_holding", false)

--- Which profile's numbers are in force. No UPower means AC: a machine that cannot say it is on
--- battery is plugged in.
idle.active_profile = mantle.power:map(function(power)
    return power.on_battery and "battery" or "ac"
end, "ac")

-- The engine starts a capability at its first read; one in the blanking stage itself would find `nil`.
mantle.outputs:get()

-- The keyboard light before the screens went dark, for the wake; `state`, so a reload in between keeps it.
local backlight = state("idle_keyboard_backlight", 100)

--- Display power and keyboard backlight move together: a lit keyboard under a dark screen means
--- blanking stopped halfway.
--- @param powered boolean
function idle.power_screens(powered)
    if idle.blanked:get() == (not powered) then
        return
    end
    -- `idle.blanked` is the `dpms` stage's `done` predicate. Setting it on a no-op arms lock and
    -- then suspend over a lit screen, and nothing retries until the next input.
    if mantle.outputs:get() == nil then
        log.warn("no screen list yet; screens left as they are")
        return
    end
    mantle.outputs:power_all(powered)
    idle.blanked:set(not powered)
    if not powered then
        local keyboard = mantle.keyboard:get()
        backlight:set(keyboard and keyboard.backlight_percent or 100)
    end
    mantle.keyboard:set_backlight(powered and backlight:get() or 0)
end

local PRIVACY_REASONS = { { "camera_users", "camera" }, { "microphone_users", "microphone" },
    { "screencast_users", "screen capture" } }

-- Its own signal with a `before`, so a manual hold does not wait for the first privacy push.
local capturing = mantle.privacy:map(function(privacy)
    local names = {}
    for _, source in ipairs(PRIVACY_REASONS) do
        if #(privacy[source[1]] or {}) > 0 then
            names[#names + 1] = source[2]
        end
    end
    return names
end, {})

--- Reasons *this config* takes a logind hold for.
---
--- Foreign holders (idle or sleep) are absent on purpose: holding because someone else holds is a
--- second block for one reason that nothing releases. [`idle.reasons`] adds them back. Playback is
--- not read here. A player that wants the screen up says so itself, and the engine honours it.
local own_reasons = computed({ capturing, idle.settings, idle.manual, recorder.recording },
    function(captures, settings, manual, recording)
        local reasons = manual and { "manual" } or {}
        -- Named separately, so "why is my laptop not sleeping" gets the real reason. No application
        -- declares these, which is why they are ours. Gated on the master switch, unlike the explicit
        -- `manual` press: with automatic actions off there are no stages to hold off.
        if settings.enabled and settings.privacy_auto_inhibit then
            reasons = util.concat(reasons, captures)
            -- Our own recorder captures without PipeWire, so `mantle.privacy` misses it.
            if recording then
                reasons[#reasons + 1] = "screen recording"
            end
        end
        return reasons
    end)

-- Make the logind hold match the reasons. Our hold is excluded from `mantle.idle.inhibitors`, so
-- readback cannot mistake it for a foreign one and skip acquiring.
local function sync_inhibit(reasons)
    local want = #reasons > 0
    if want == holding:get() then
        return
    end
    holding:set(want)
    if want then
        mantle.idle:inhibit(table.concat(reasons, " + "))
    else
        mantle.idle:release_inhibit()
    end
end
own_reasons:on_change(sync_inhibit)
-- Registering fires nothing, and a reload drops queued changes while a failed one leaves no handler:
-- without this call such a change would leave the hold wrong.
sync_inhibit(own_reasons:get())

--- The compositor's last hold has not been confirmed since input resumed.
idle.stale = mantle.idle:map(function(foreign)
    return foreign.compositor_hold_stale
end, false)

--- Whether a foreign logind `sleep` block hold is keeping the session awake.
idle.sleep_held = computed({ idle.settings, mantle.idle }, function(settings, foreign)
    return settings.sleep_holds_keep_awake and foreign.sleep_inhibited
end, false)

--- Display label for one foreign inhibitor. `who` is empty through xdg-desktop-portal, so `why`
--- ("Playing video") is the only label; Electron apps send their executable path.
--- @param inhibitor IdleInhibitor
--- @param applications ApplicationsState?
--- @return string
local function inhibitor_label(inhibitor, applications)
    local who = inhibitor.who:match("[^/]*$")
    local app = util.app_entry(applications, who)
    who = app and app.name or who
    return who ~= "" and who
        or inhibitor.why ~= "" and inhibitor.why
        or "another application"
end

--- Everything currently named as holding the session awake, ours and foreign.
idle.reasons = computed({ own_reasons, idle.settings, mantle.idle, mantle.applications },
    function(own, settings, foreign, applications)
        local reasons = util.concat(own)
        local seen = {}
        local function add_foreign(list)
            for _, inhibitor in ipairs(list) do
                local label = inhibitor_label(inhibitor, applications)
                if not seen[label] then
                    seen[label] = true
                    reasons[#reasons + 1] = label
                end
            end
        end
        add_foreign(foreign.inhibitors)
        if settings.sleep_holds_keep_awake then
            add_foreign(foreign.sleep_inhibitors)
        end
        return reasons
    end, {})

--- Only the compositor's old answer remains; no current holder is named.
idle.unconfirmed = computed({ idle.stale, idle.reasons }, function(stale, reasons)
    return stale and #reasons == 0
end)

--- Sentence naming the holders. `inhibited` outruns [`idle.reasons`], which left an empty list: our
--- own hold is excluded from `mantle.idle.inhibitors`, and a surface inhibitor names nothing.
--- @param reasons string[]
--- @param inhibited boolean
--- @param stale boolean
--- @return string
function idle.held_text(reasons, inhibited, stale)
    if #reasons > 0 then
        -- A list, not a sentence: a holder's own `why` is a clause, and reads as one after a colon.
        return "Held awake by: " .. table.concat(reasons, ", ")
    end
    if stale then
        return "Compositor hold last seen · checking after input stops"
    end
    return inhibited and "Held awake by something that did not name itself" or "Nothing is holding this awake"
end

--- Anything holding the session awake, unnamed holders included: `inhibited` and `sleep_inhibited`
--- are the authoritative `BlockInhibited` gates, so an unreadable `who` still stops the countdown.
idle.inhibited = computed({ idle.reasons, idle.sleep_held, mantle.idle }, function(reasons, sleep_held, foreign)
    return #reasons > 0 or foreign.inhibited or sleep_held
end, false)

--- Runnable stages by time. `at` is seconds since the last input, `delay` what is left of it once the stage arms.
--- @param settings table the result of [`idle.read`]
--- @param profile string `"ac"` or `"battery"`
--- @return { list: table[], total: integer }
function idle.plan(settings, profile)
    local list = {}
    for index, stage in ipairs(STAGES) do
        local at = settings[profile][stage.key]
        if at > 0 then
            list[#list + 1] = { key = stage.key, icon = stage.icon, title = stage.title, at = at, rank = index }
        end
    end
    table.sort(list, function(left, right)
        if left.at ~= right.at then return left.at < right.at end
        return left.rank < right.rank
    end)
    local from, slept = 0, false
    for _, entry in ipairs(list) do
        entry.delay = entry.at - from
        -- Counted from the last input: the stage before may be done early by hand, and sleep may be tried late.
        entry.whole = entry.delay == 0 or slept
        from, slept = entry.at, entry.key == "suspend"
    end
    return { list = list, total = from }
end

--- Currently armed stage from `plan`, or `nil`: the first one not yet `done`. Sleep lets the rest go on
--- once tried, and arms again after them. Recomputed every tick, so an unlock disarms the rest by itself.
--- @param plan table [`idle.schedule`]'s value
--- @param now number `mantle.clock`'s `monotonic`
--- @return table? one entry of `plan.list`
function idle.armed(plan, now)
    local slept, again = idle.slept:get(), nil
    for _, entry in ipairs(plan.list) do
        local stage = stage_of(entry.key)
        if entry.key == "suspend" and (slept >= idle.since:get() or now - slept < RETRY) then
            again = entry
        elseif not (stage and stage.done and stage.done() == true) then
            return entry
        end
    end
    return again
end

--- Seconds until `entry`, armed at `at`, fires.
function idle.left(entry, at, now)
    local left = entry.whole and entry.at - (now - idle.since:get()) or entry.delay - (now - at)
    if entry.key == "suspend" then left = math.max(left, RETRY - (now - idle.slept:get())) end
    return left
end

idle.enabled = idle.settings:map(function(settings)
    return settings.enabled
end)

idle.schedule = computed({ idle.settings, idle.active_profile }, idle.plan)

--- The armed stage from the stamp `modules/global/idle.lua` writes, and the seconds `left` until it fires. No stage
--- is `{ key = "", left = 0 }`.
idle.arming = computed({ mantle.clock, idle.stamp, idle.schedule }, function(system, stamp, plan)
    local entry = util.find(plan.list, function(stage) return stage.key == stamp.key end)
    return { key = entry and entry.key or "", left = entry and idle.left(entry, stamp.at, system.monotonic) or 0 }
end, { key = "", left = 0 })

return idle

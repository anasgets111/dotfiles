-- Idle settings, stages and inhibitor state. Loading this module fires no idle actions;
-- `modules/global/idle.lua` runs the clock, stamps each arming and fires the stages.
--
-- One one-second threshold counted on `mantle.clock`'s `monotonic`, not one per stage: the panel's
-- "idle 0:42" readout needs the tick anyway, and a stage arms when its predecessor reports `done`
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
local icons = require("config.icons")

local idle = {}

-- One registration; this threshold handles both display wake and counting.
idle.TICK = 1

-- Default stage order. `options` is in seconds.
local STAGES = {
    {
        key = "dpms",
        title = "Turn off displays",
        detail = "Until input comes back",
        icon = icons.display,
        options = { 30, 60, 120, 300, 600, 900 },
        -- The stage after this one waits for it.
        done = function()
            return idle.blanked:get()
        end,
    },
    {
        key = "lock",
        title = "Lock screen",
        detail = "Needs your password to come back",
        icon = icons.lock,
        options = { 30, 60, 120, 300, 600, 900, 1800 },
        -- Unlocking makes it false and disarms every following stage.
        done = function()
            local lock = mantle.lock:get()
            return lock ~= nil and lock.active
        end,
    },
    {
        key = "suspend",
        title = "Suspend",
        detail = "Sleeps the machine",
        icon = icons.sleep,
        options = { 300, 600, 900, 1800, 3600, 7200 },
        -- Terminal: nothing waits behind it, and a suspended machine is not idle. A stage without
        -- `done` never satisfies a successor.
    },
}

--- Stage by key, or `nil`; used to validate an `order` entry read from disk.
--- @param key string
--- @return table?
function idle.stage(key)
    return util.find(STAGES, function(stage) return stage.key == key end)
end

-- Profile fallbacks; `idle.read` spells out the shared keys' own. `lib/store.lua` seeds `idle = {}`,
-- so these are the only defaults. Stage seconds count from the preceding stage, so lowering the
-- blank timeout cannot shorten the lock gap. `enabled` defaults false: true could blank a screen
-- while its owner reads.
local DEFAULTS = {
    ac = { dpms_on = true, dpms_sec = 300, lock_on = true, lock_sec = 600, suspend_on = false, suspend_sec = 1800 },
    battery = { dpms_on = true, dpms_sec = 120, lock_on = true, lock_sec = 180, suspend_on = true, suspend_sec = 600 },
}

-- Each stage exactly once: drop unknown and duplicate names, append missing ones in declaration
-- order. Repairs a hand-edited `state.json` and files predating a new stage.
local function resolve_order(stored)
    local seen, out = {}, {}
    for _, key in ipairs(type(stored) == "table" and stored or {}) do
        if type(key) == "string" and not seen[key] and idle.stage(key) then
            seen[key] = true
            out[#out + 1] = key
        end
    end
    for _, stage in ipairs(STAGES) do
        if not seen[stage.key] then
            out[#out + 1] = stage.key
        end
    end
    return out
end

--- Fill every missing key: `persistent_table` seeds only the top-level `idle`, so an older
--- `state.json` can be missing a stage timeout.
--- @param stored table? `store.idle`'s payload
--- @return table
function idle.read(stored)
    stored = type(stored) == "table" and stored or {}
    ---@type table<string, any>
    local out = {
        enabled = stored.enabled == true,
        privacy_auto_inhibit = stored.privacy_auto_inhibit ~= false,
        sleep_holds_keep_awake = stored.sleep_holds_keep_awake ~= false,
        order = resolve_order(stored.order),
    }
    for name, fallback in pairs(DEFAULTS) do
        local held = type(stored[name]) == "table" and stored[name] or {}
        local profile = {}
        for key, default in pairs(fallback) do
            local value = held[key]
            if type(value) ~= type(default) then
                value = default
            end
            profile[key] = value
        end
        out[name] = profile
    end
    return out
end

idle.settings = store.idle:map(idle.read)

--- One `store:set`. `order` is a list; a merge would keep stale keys.
--- @param patch table
function idle.write(patch)
    local current = idle.read(store.idle:get())
    for key, value in pairs(patch) do
        current[key] = value
    end
    store:set("idle", current)
end

--- Timeout words: `"Off"`, `"45s"`, `"5m"`, `"1m 30s"`, `"2h"`.
--- @param sec integer?
--- @return string
function idle.format(sec)
    if sec == nil or sec <= 0 then
        return "Off"
    end
    if sec < 60 then
        return string.format("%ds", sec)
    end
    if sec % 3600 == 0 then
        return string.format("%dh", sec // 3600)
    end
    if sec % 60 == 0 then
        return string.format("%dm", sec // 60)
    end
    return string.format("%dm %ds", sec // 60, sec % 60)
end

--- Clock duration for the two counters: `"0:42"`, `"14:03"`.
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

--- Arming time in `mantle.clock:now()`, keyed by `stage.key`. Missing means not armed; the
--- stamp makes delay relative, and clearing it makes unlock undo the sequence.
idle.armed_at = state("idle_armed_at", {})

--- Which profile [`idle.armed_at`]'s stamp was taken under, so `modules/global/idle.lua` can
--- re-stamp on a switch instead of measuring one profile's timeout against the other's stamp.
idle.armed_profile = state("idle_armed_profile", "")

--- Whether the displays are off because `modules/global/idle.lua` turned them off.
idle.blanked = state("idle_blanked", false)

--- The arming stamp each stage has fired for. `dpms` and `lock` report `done` and the walk moves
--- past them; terminal `suspend` observes nothing, and without this re-ran every tick.
idle.fired_at = state("idle_fired_at", {})

--- The bar button's own hold.
idle.manual = state("idle_manual", false)

--- Whether a logind inhibitor is out in our name. Not derived from [`idle.reasons`]: the calls are
--- counted, and a wrong count leaks one.
local holding = state("idle_holding", false)

--- `"ac"` or `"battery"` for a `mantle.power` payload.
function idle.profile_of(power)
    return (power ~= nil and power.on_battery == true) and "battery" or "ac"
end

--- Which profile's numbers are in force. No UPower means AC: a machine that cannot say it is on
--- battery is plugged in.
idle.active_profile = mantle.power:map(idle.profile_of, "ac")

local PRIVACY_REASONS = { { "camera_users", "camera" }, { "microphone_users", "microphone" },
    { "screencast_users", "screen capture" } }

--- Reasons *this config* would take a logind hold for. Pure and payload-based, so
--- `modules/global/idle.lua` can pass `on_change`'s value rather than read a stale `computed`.
---
--- Foreign holders (idle or sleep) are absent on purpose: holding because someone else holds is a
--- second block for one reason that nothing releases. [`idle.reasons`] adds them back. Playback is
--- not read here. A player that wants the screen up says so itself, and the engine honours it.
--- @param privacy table? `mantle.privacy`'s payload
--- @param settings table the result of [`idle.read`]
--- @param manual boolean
--- @return string[]
local function own_reasons(privacy, settings, manual)
    local reasons = {}
    if manual then
        reasons[#reasons + 1] = "manual"
    end
    -- Named separately, so "why is my laptop not sleeping" gets the real reason. No application
    -- declares these, which is why they are ours. Gated on the master switch, unlike the explicit
    -- `manual` press: with automatic actions off there are no stages to hold off.
    if settings.enabled and settings.privacy_auto_inhibit then
        for _, source in ipairs(PRIVACY_REASONS) do
            if #((privacy or {})[source[1]] or {}) > 0 then
                reasons[#reasons + 1] = source[2]
            end
        end
    end
    return reasons
end

--- The compositor's last hold has not been confirmed since input resumed.
idle.stale = mantle.idle:map(function(foreign)
    return foreign ~= nil and foreign.compositor_hold_stale == true
end, false)

--- Whether a foreign logind `sleep` block hold is keeping the session awake under `settings`.
--- @param settings table the result of [`idle.read`]
--- @param foreign IdleState? `mantle.idle`'s payload
--- @return boolean
function idle.sleep_held(settings, foreign)
    return settings.sleep_holds_keep_awake and foreign ~= nil and foreign.sleep_inhibited == true
end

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
idle.reasons = computed({ mantle.privacy, idle.settings, idle.manual, mantle.idle, mantle.applications },
    function(privacy, settings, manual, foreign, applications)
        local reasons = own_reasons(privacy, settings, manual)
        local seen = {}
        local function add_foreign(list)
            for _, inhibitor in ipairs(list or {}) do
                local label = inhibitor_label(inhibitor, applications)
                if not seen[label] then
                    seen[label] = true
                    reasons[#reasons + 1] = label
                end
            end
        end
        add_foreign(foreign and foreign.inhibitors)
        if settings.sleep_holds_keep_awake then
            add_foreign(foreign and foreign.sleep_inhibitors)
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
idle.inhibited = computed({ idle.reasons, idle.settings, mantle.idle }, function(reasons, settings, foreign)
    return #reasons > 0
        or (foreign ~= nil and foreign.inhibited == true)
        or idle.sleep_held(settings, foreign)
end, false)

--- Make the logind hold match the reasons. One writer, called by everything that can change the
--- answer; three callers counting take/drop themselves would disagree.
function idle.sync_inhibit()
    -- Our hold is excluded from `mantle.idle.inhibitors`, so readback cannot mistake it for a foreign
    -- one and skip acquiring.
    local reasons = own_reasons(mantle.privacy:get(), idle.read(store.idle:get()), idle.manual:get())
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

--- Flip the bar button's hold and settle its inhibitor.
--- @param on boolean
function idle.set_manual(on)
    idle.manual:set(on)
    idle.sync_inhibit()
end

--- Runnable stages in order with their post-arming delays. `at` is a display total; a stage's clock
--- starts when it arms.
--- @param settings table the result of [`idle.read`]
--- @param profile string `"ac"` or `"battery"`
--- @return { list: table[], total: integer }
function idle.plan(settings, profile)
    local numbers = settings[profile]
    local list = {}
    local from = 0
    for _, key in ipairs(settings.order) do
        local stage = idle.stage(key)
        local delay = stage and numbers[key .. "_sec"] or 0
        if stage and numbers[key .. "_on"] and delay > 0 then
            from = from + delay
            list[#list + 1] = { key = key, icon = stage.icon, title = stage.title, at = from, delay = delay }
        end
    end
    return { list = list, total = from }
end

--- Currently armed stage from `plan`, or `nil`: the first one not yet `done`. A stage
--- without `done` ends the chain. Recomputed every tick, so an unlock disarms the rest by itself.
--- @param plan table the result of [`idle.plan`]
--- @return table? one entry of `plan.list`
function idle.armed(plan)
    for _, entry in ipairs(plan.list) do
        local stage = idle.stage(entry.key)
        if not (stage and stage.done and stage.done() == true) then
            return entry
        end
    end
end

--- Move one stage `step` places, keeping the other stages in order.
--- @param key string
--- @param step integer Negative earlier, positive later.
function idle.move(key, step)
    local order = idle.read(store.idle:get()).order
    local at
    for index, name in ipairs(order) do
        if name == key then
            at = index
        end
    end
    local to = at and at + step
    if to == nil or to == at or to < 1 or to > #order then
        return
    end
    table.insert(order, to, table.remove(order, at))
    idle.write({ order = order })
end

idle.enabled = idle.settings:map(function(settings)
    return settings.enabled
end)

idle.schedule = computed({ idle.settings, idle.active_profile }, idle.plan)

--- Armed stage and elapsed time from the stamp `modules/global/idle.lua` writes. No stage is
--- `{ key = "", elapsed = 0 }`.
idle.arming = computed({ mantle.clock, idle.armed_at }, function(system, stamps)
    local now = (system and system.monotonic) or 0
    for key, at in pairs(stamps or {}) do
        return { key = key, elapsed = math.max(0, now - at) }
    end
    return { key = "", elapsed = 0 }
end, { key = "", elapsed = 0 })

--- Seat idle duration in seconds, or `0` while awake.
idle.elapsed = computed({ mantle.clock, idle.since }, function(system, since)
    if since == 0 then
        return 0
    end
    local now = (system and system.monotonic) or 0
    return math.max(0, now - since)
end, 0)

return idle

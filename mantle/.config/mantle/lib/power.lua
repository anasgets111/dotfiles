-- Ending or pausing the session, for the Power panel, the launcher and the updater.
local icons = require("config.icons")
local actions = require("lib.actions")
local compositor = require("lib.compositor")
local idle = require("lib.idle")
local updates = require("lib.updates")
local util = require("lib.util")

local power = {}

local VERBS = { sleep = "suspend", restart = "reboot", power_off = "poweroff" }
local LABELS = { sleep = "Sleep", restart = "Restart", power_off = "Power off", log_out = "Log out" }

-- What stopped the last try, a `PowerProblem`, else empty. Whoever asked shows it as a question and clears it.
power.refused = state("power_refused", {})

---@class PowerProblem
---@field key string
---@field title string "T3 Code is keeping it awake"
---@field detail string "Sleep anyway?", or why it failed.
---@field anyway boolean Asking again overrides it.

-- What `systemctl` said, for a person.
---@return PowerProblem
local function problem_of(key, said)
    local names = {}
    for who, why in said:gmatch('inhibited by "(.-)" %(PID .-reason is "([^\n]-)"%.') do
        names[#names + 1] = idle.holder_name({ who = who, why = why }, mantle.applications:get())
    end
    local user = said:match("User (.-) is logged in")
    local label = LABELS[key]
    if names[1] or user then
        local who = names[1] and util.humanize(names[1]) or ""
        local more = #names > 1
        if more then who = string.format("%s and %d more", who, #names - 1) end
        return {
            key = key,
            title = not names[1] and user .. " is logged in too"
                or who .. (key == "sleep" and (more and " are keeping it awake" or " is keeping it awake")
                    or (more and " ask it to stay on" or " asks it to stay on")),
            detail = label .. " anyway?",
            anyway = true,
        }
    end
    local reason = said:match("failed: ([^\n]+)") or said:match("([^\n]+)")
    return {
        key = key,
        title = "Could not " .. label:lower(),
        detail = reason and util.sentence(reason) or "The system did not say why.",
        anyway = false,
    }
end

function power.lock()
    mantle.lock:lock()
end

---@param key "sleep"|"restart"|"power_off"|"log_out"
---@param done fun(problem?: PowerProblem) Once the system has agreed or refused.
--- `anyway` goes past whatever blocks it, which asks for the password: `done` comes first, and a failure is a
--- notification.
---@param anyway? boolean
function power.run(key, done, anyway)
    if key == "log_out" then
        return done(not compositor.logout() and problem_of(key, "This desktop has no command for it") or nil)
    end
    -- Without the check it is logind that refuses, and does not say who is in the way.
    process.capture("sh",
        { "-c", 'exec systemctl --check-inhibitors="$1" "$2" 2>&1', "sh", anyway and "no" or "yes", VERBS[key] },
        function(said, code)
            -- A reload cut it short.
            if not code then return end
            local problem = code ~= 0 and problem_of(key, said) or nil
            if not anyway then
                done(problem)
            elseif problem then
                process.detach("notify-send", { "-a", "Power", problem.title, problem.detail })
            end
        end)
    if anyway then done() end
end

--- The two lines that ask before `label`: what stopped it, or the update it would break.
---@param label string
function power.question(label)
    return computed({ power.refused, power.blocked_by_update }, function(refused, updating)
        return refused.title or updating or ""
    end), power.refused:map(function(refused) return refused.detail or label .. " anyway?" end)
end

--- "Updating, 4 of 24" while an update runs, which all but sleep would break, else false. Ask before those three,
--- and count down only after the answer.
power.blocked_by_update = computed({ updates.phase, updates.progress }, function(phase, progress)
    if phase ~= "running" then return false end
    return progress.count ~= "" and "Updating, " .. progress.count or "Updating now"
end, false)

actions.add { id = "lock", name = "Lock", icon = icons.lock, group = "Power", at = 1, words = "lock screen", run = power.lock }
actions.add {
    id = "sleep", name = "Sleep", icon = icons.idle, group = "Power", at = 2, words = "suspend, sleep",
    careful = true, power = "sleep",
}
actions.add {
    id = "log-out", name = "Log out", icon = icons.logout, group = "Power", at = 3,
    words = "log out, logout, sign out", careful = true, danger = "Logging out", power = "log_out",
}
actions.add {
    id = "restart", name = "Restart", icon = icons.restart, group = "Power", at = 4, words = "restart, reboot",
    careful = true, danger = "Restarting", power = "restart",
}
actions.add {
    id = "power-off", name = "Power off", icon = icons.power, group = "Power", at = 5,
    words = "power off, poweroff, shut down, shutdown, turn off, off",
    careful = true, danger = "Powering off", power = "power_off",
}

return power

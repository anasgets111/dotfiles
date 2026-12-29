-- Ending or pausing the session, for the Power panel and the launcher. `process.detach`, so a shell crash
-- cannot take a shutdown with it.
local compositor = require("lib.compositor")
local updates = require("lib.updates")

local power = {}

function power.lock()
    mantle.lock:lock()
end

function power.sleep()
    process.detach("systemctl", { "suspend" })
end

power.log_out = compositor.logout

function power.restart()
    process.detach("systemctl", { "reboot" })
end

function power.power_off()
    process.detach("systemctl", { "poweroff" })
end

--- "Updating, 4 of 24" while an update runs, which `log_out`, `restart` and `power_off` would break, else
--- false. Ask before those three, and count down only after the answer.
power.blocked_by_update = computed({ updates.phase, updates.progress }, function(phase, progress)
    if phase ~= "running" then return false end
    return progress.count ~= "" and "Updating, " .. progress.count or "Updating now"
end, false)

return power

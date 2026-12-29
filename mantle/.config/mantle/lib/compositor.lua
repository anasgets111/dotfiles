-- Session commands the two compositors spell differently. `systemctl reboot`/`poweroff`/`suspend`
-- are not here: logind answers to both, so they need no branch.
local LOGOUT = {
    niri = { "niri", { "msg", "action", "quit", "--skip-confirmation" } },
    hyprland = { "uwsm", { "stop" } },
}

local compositor = {}

--- False where no command is known.
---@return boolean
function compositor.logout()
    local workspaces = mantle.workspaces:get()
    local name = workspaces and workspaces.compositor
    local command = LOGOUT[name or ""]
    if command == nil then
        log.warn(("no logout command for compositor %s; nothing ran"):format(tostring(name)))
        return false
    end
    process.detach(command[1], command[2])
    return true
end

return compositor

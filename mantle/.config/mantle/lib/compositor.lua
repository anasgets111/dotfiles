-- Session commands the two compositors spell differently. `systemctl reboot`/`poweroff`/`suspend`
-- are not here: logind answers to both, so they need no branch.
--
-- Hyprland 0.56 parses its command socket as Lua, so a dispatcher is `hl.dsp.<name>(...)` and the
-- pre-0.56 `dispatch exit` dies in that parser.
local LOGOUT = {
    niri = { "niri", { "msg", "action", "quit", "--skip-confirmation" } },
    hyprland = { "hyprctl", { "dispatch", "hl.dsp.exit()" } },
}

local compositor = {}

function compositor.logout()
    local workspaces = mantle.workspaces:get()
    local name = workspaces and workspaces.compositor
    local command = LOGOUT[name or ""]
    if command == nil then
        log.warn(("no logout command for compositor %s; nothing ran"):format(tostring(name)))
        return
    end
    process.detach(command[1], command[2])
end

return compositor

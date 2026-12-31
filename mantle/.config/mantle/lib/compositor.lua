-- Commands the two compositors spell differently: ending the session and taking a screenshot. `systemctl`
-- `reboot`/`poweroff`/`suspend` are not here: logind answers to both, so they need no branch.
local actions = require("lib.actions")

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

-- hdrshot takes a region or a screen; only niri takes a window.
local on_niri = mantle.workspaces:map(function(workspaces) return workspaces.compositor == "niri" end, false)
local function screenshot(niri, hyprland)
    return function()
        if on_niri:get() then
            process.detach("niri", { "msg", "action", niri })
        else
            process.detach("hdrshot", { hyprland })
        end
    end
end

actions.add {
    id = "screenshot-region",
    name = "Screenshot a region",
    capture = { "region", "picture" },
    group = "Screen",
    at = 1,
    words = "screenshot, capture, snip",
    after_close = true,
    run = screenshot("screenshot", "region"),
}
actions.add {
    id = "screenshot",
    name = "Take a screenshot",
    capture = { "screen", "picture" },
    group = "Screen",
    at = 2,
    words = "screenshot, capture, screen, print screen, whole screen",
    after_close = true,
    run = screenshot("screenshot-screen", "output"),
}
actions.add {
    id = "screenshot-window",
    name = "Screenshot a window",
    capture = { "window", "picture" },
    group = "Screen",
    at = 3,
    words = "screenshot, capture",
    visible = on_niri,
    after_close = true,
    run = screenshot("screenshot-window"),
}

return compositor

-- A join that needs words from the user: a password for a listed network, or a hidden network's name and
-- then its password. Passwords stay native.
local disclosure = require("lib.disclosure")
local util = require("lib.util")
local M = {}

--- Why a join failed. NetworkManager turns down a password of the wrong length with a raw D-Bus error.
---@param message string
function M.reason(message)
    return message:find("wireless-security.psk", 1, true) and "A Wi-Fi password has 8 to 63 characters."
        or util.sentence(message)
end

M.hidden_open = disclosure.state("network_hidden_open", false)
-- The live text, and the name once it is submitted.
M.hidden_draft = state("network_hidden_draft", "")
M.hidden_ssid = state("network_hidden_ssid", "")

-- The network last asked about, and whether an attempt at it failed: its field stays up while the typed key
-- is tried, when the engine asks nothing.
local last_asked = state("network_asked", "")
M.failed_once = state("network_asked_again", false)

-- The network whose password field is up, "" without one.
M.asked = computed({ mantle.network, last_asked }, function(network, last)
    return network.password_ssid or last ~= "" and network.connecting_ssid == last and last or ""
end, "")

-- The hidden name is being tried: the engine has it and asks nothing.
M.hidden_waiting = computed({ mantle.network, M.hidden_ssid }, function(network, name)
    return name ~= "" and network.connecting_ssid == name
end, false)

mantle.network:on_change(function(network)
    local ssid = network.password_ssid
    if ssid then
        local error = network.connect_error
        M.failed_once:set(error ~= nil and error.ssid == ssid)
        last_asked:set(ssid)
    end
end)

-- `cancel_connect` drops a parked prompt or the last error and is a no-op without either, so every closing path can call this.
function M.clear()
    M.hidden_open:set(false)
    M.hidden_draft:set("")
    M.hidden_ssid:set("")
    last_asked:set("")
    M.failed_once:set(false)
    mantle.network:cancel_connect()
end

-- Cancel also stops a join in flight; closing the panel does not, so a join survives it.
function M.cancel()
    mantle.network:abort_connect()
    M.clear()
end

return M

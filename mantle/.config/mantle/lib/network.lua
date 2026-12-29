-- What a network reading means: its glyph, the Wi-Fi device behind it and how strong it is.
local icons = require("config.icons")
local util = require("lib.util")

local network = {}

function network.glyph(state)
    if state == nil then
        return icons.wifi_none
    end
    if state.ssid == "Ethernet" then
        return icons.ethernet
    end
    -- A dead radio and a live one joined to nothing are different pictures.
    if not state.networking_enabled or not state.wifi_enabled then
        return icons.wifi_off
    end
    if state.ssid == nil then
        return icons.wifi_none
    end
    return icons.wifi[network.signal_tier(network.primary_wifi(state).strength)]
end

local JOINING = { prepare = true, config = true, need_auth = true, ip_config = true, ip_check = true, secondaries = true }

-- The SSID a Wi-Fi device is joining, by the shell or by NetworkManager alone (autoconnect, roam,
-- nmcli): "" until association names it, else nil.
function network.wifi_joining(device)
    return device.connecting_ssid or JOINING[device.state] and (device.ssid or "") or nil
end

-- "Connecting to <ssid>…" for the first of `devices` joining, else nil.
function network.joining_text(devices)
    for _, device in ipairs(devices or {}) do
        local ssid = network.wifi_joining(device)
        if ssid then
            return ssid == "" and "Connecting…" or "Connecting to " .. ssid .. "…"
        end
    end
end

-- The primary Wi-Fi interface, or an empty table without Wi-Fi hardware.
function network.primary_wifi(state)
    return state and state.wifi_devices[1] or {}
end

function network.signal_tier(strength)
    local percent = strength or 0
    return percent >= 95 and 4 or percent >= 80 and 3 or percent >= 50 and 2 or 1
end

local STRENGTH = { "weak", "fair", "good", "strong" }

--- "5 GHz, good signal", or "Good signal" without a band.
function network.link_text(ap)
    local signal = STRENGTH[network.signal_tier(ap.strength)] .. " signal"
    return ap.band ~= "" and ap.band .. ", " .. signal or util.humanize(signal)
end

-- Band metadata lives in the AP list; wired links have no entry.
---@param device WifiDeviceInfo?
---@return AccessPointInfo? # The associated access point, or `nil`.
function network.active_access_point(device)
    return util.find(device and device.available_networks, function(ap) return ap.active end)
end

return network

-- The bar has room for signal strength, not a network name, so the SSID lives in the tooltip and
-- panel.
local network_lib = require("lib.network")
local icon_button = require("components.icon_button")
local tooltip = require("components.tooltip")
local ui_state = require("lib.ui_state")
local network_panel = require("modules.bar.panels.network_panel")

local SLOT = "network"

local open = ui_state.panel_toggler(network_panel.kind)

local network_module = icon_button(mantle.network:map(network_lib.glyph, network_lib.glyph()), nil, {
    slot = SLOT,
    accessible_name = "Network",
    on_buttons = { left = open, right = open },
    selected = ui_state.panel_showing(network_panel.kind),
    flat = true,
    -- On for a link carrying the default route, which `connected` means, not a bare association.
    -- The band is in the tooltip.
    state = mantle.network:map(function(network)
        return network.connected and "on" or "off"
    end, "off"),
    visible = mantle.network:map(function() return true end, false),
})

local network_text = mantle.network:map(function(network)
    local wifi = network_lib.primary_wifi(network)
    local ap = network_lib.active_access_point(wifi)
    local wifi_ip = wifi.wifi_ip or "--"
    if network.ssid == "Ethernet" then
        return {
            text = "Ethernet",
            detail = "IP: " .. (network.ethernet_ip or "--"),
            secondary = ap and string.format("Wi-Fi: %s (%d%%) · IP: %s", ap.ssid, ap.strength, wifi_ip) or "",
        }
    end
    -- The primary's joined network, the one `ssid` names.
    if ap and ap.ssid ~= "" then
        local strength = ap.strength > 0 and ap.strength .. "%" or "--"
        return {
            text = string.format("%s (%s)%s", ap.ssid, strength, ap.band ~= "" and " • " .. ap.band or ""),
            detail = "IP: " .. wifi_ip,
            secondary = network.ethernet_ip and "Ethernet: IP: " .. network.ethernet_ip or "",
        }
    end
    return {
        text = network_lib.joining_text(network.wifi_devices) or network.wifi_enabled and "Disconnected" or
            "Wi-Fi radio: off",
        detail = "No network connection",
        secondary = "",
    }
end, { text = "", detail = "", secondary = "" })

local network_tooltip = tooltip({
    slot = SLOT,
    lines = network_text,
    actions = { "click for networks" },
})

return { indicator = network_module, tooltips = { network_tooltip } }

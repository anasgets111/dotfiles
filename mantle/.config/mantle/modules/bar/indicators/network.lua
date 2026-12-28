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

local function network_text_of(network)
    if network == nil then
        return { text = "Network: initializing…", detail = "", secondary = "" }
    end
    local ap = network_lib.active_access_point(network_lib.primary_wifi(network))
    if network.ssid == "Ethernet" then
        return {
            text = "Ethernet",
            detail = string.format("IP: %s", network.ethernet_ip or "--"),
            secondary = ap and
                string.format("Wi-Fi: %s (%d%%) · IP: %s", ap.ssid, ap.strength or 0,
                    network_lib.primary_wifi(network).wifi_ip or "--") or
                "",
        }
    end
    if network.ssid ~= nil and network.ssid ~= "" then
        local percent = network_lib.primary_wifi(network).strength or 0
        local strength = percent > 0 and string.format("%d%%", percent) or "--"
        local ap_band = ap and ap.band or ""
        return {
            text = string.format("%s (%s)%s", network.ssid, strength, ap_band ~= "" and " • " .. ap_band or ""),
            detail = string.format("IP: %s", network_lib.primary_wifi(network).wifi_ip or "--"),
            secondary = network.ethernet_ip and string.format("Ethernet: IP: %s", network.ethernet_ip) or "",
        }
    end
    return {
        text = network_lib.joining_text(network.wifi_devices) or network.wifi_enabled and "Disconnected" or
            "Wi-Fi radio: off",
        detail = "No network connection",
        secondary = "",
    }
end
local network_text = mantle.network:map(network_text_of, network_text_of())

local network_tooltip = tooltip({
    slot = SLOT,
    lines = network_text,
    actions = { "click for networks" },
})

return { indicator = network_module, tooltips = { network_tooltip } }

local network_lib = require("lib.network")
local button = require("modules.bar.button")
local tooltip = require("components.tooltip")
local ui_state = require("lib.ui_state")
local network_panel = require("modules.bar.panels.network_panel")

local SLOT = "network"
local open = ui_state.panel_toggler(network_panel.kind)

local function lines_of(network)
    local ap = network_lib.active_access_point(network_lib.primary_wifi(network))
    local joining = network_lib.joining_text(network.wifi_devices)
    if network.ssid == "Ethernet" then
        return { "Ethernet", network_lib.no_internet(network) and "No internet"
        or ap and "Wi-Fi is on " .. ap.ssid or "Connected" }
    elseif joining then
        return { joining }
    elseif ap and ap.ssid ~= "" then
        return { ap.ssid, network_lib.link_text(ap, network) }
    elseif not network.networking_enabled then
        return { "Networking is off" }
    elseif not network.wifi_present then
        return { "Not connected" }
    elseif not network.wifi_enabled then
        return { "Wi-Fi is off" }
    end
    return { "Not connected", "Click to pick a network" }
end

return {
    indicator = button.new {
        slot = SLOT,
        name = "Network",
        glyph = mantle.network:map(network_lib.glyph, network_lib.glyph()),
        on = { left = open, right = open },
        open = ui_state.panel_showing(network_panel.kind),
        visible = mantle.network:map(function() return true end, false),
    },
    tooltips = { tooltip { slot = SLOT, lines = mantle.network:map(lines_of, {}) } },
}

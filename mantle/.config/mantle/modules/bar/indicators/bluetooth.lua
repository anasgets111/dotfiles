local icons = require("config.icons")
local util = require("lib.util")
local button = require("modules.bar.button")
local tooltip = require("components.tooltip")
local ui_state = require("lib.ui_state")
local bluetooth_panel = require("modules.bar.panels.bluetooth_panel")

local SLOT = "bluetooth"
local open = ui_state.panel_toggler(bluetooth_panel.kind)

local function words(device)
    local name = device.name ~= "" and device.name or device.mac
    return device.battery and string.format("%s, %d%%", name, device.battery) or name
end

local function lines_of(bluetooth)
    if not bluetooth.available then
        return { "No Bluetooth adapter" }
    elseif not bluetooth.enabled then
        return { "Bluetooth is off" }
    end
    local devices = util.map(util.sorted_by_name(bluetooth.connected_devices), words)
    if #devices == 0 then
        return { "No device connected", bluetooth.discovering and "Looking for devices" or "Click to pick one" }
    end
    return { devices[1], table.concat(devices, "\n", 2) }
end

return {
    indicator = button.new {
        slot = SLOT,
        name = "Bluetooth",
        glyph = mantle.bluetooth:map(function(bluetooth)
            return not bluetooth.enabled and icons.bt_off or #bluetooth.connected_devices > 0 and icons.bt_conn or
                icons.bt_on
        end, icons.bt_off),
        on = { left = open, right = open, middle = open },
        open = ui_state.panel_showing(bluetooth_panel.kind),
    },
    tooltips = { tooltip {
        slot = SLOT, panel = bluetooth_panel.kind, lines = mantle.bluetooth:map(lines_of, { "Bluetooth" }),
    } },
}

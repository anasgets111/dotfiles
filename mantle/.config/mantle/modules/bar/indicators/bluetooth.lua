local icons = require("config.icons")
local util = require("lib.util")
local icon_button = require("components.icon_button")
local tooltip = require("components.tooltip")
local ui_state = require("lib.ui_state")
local bluetooth_panel = require("modules.bar.panels.bluetooth_panel")

local SLOT = "bluetooth"

local function by_state(off, connected, on)
    return mantle.bluetooth:map(function(bluetooth)
        if not bluetooth.enabled then
            return off
        end
        return #bluetooth.connected_devices > 0 and connected or on
    end, off)
end

local open = ui_state.panel_toggler(bluetooth_panel.kind)

local bluetooth_module = icon_button(by_state(icons.bt_off, icons.bt_conn, icons.bt_on), nil, {
    slot = SLOT,
    accessible_name = "Bluetooth",
    on_buttons = { left = open, right = open, middle = open },
    selected = ui_state.panel_showing(bluetooth_panel.kind),
    flat = true,
    -- Powered with nothing connected is not news: it dims like off, and its glyph still differs.
    state = by_state("off", "on", "off"),
})

local function lines_of(bluetooth)
    if not bluetooth.available then
        return { "Bluetooth: unavailable" }
    elseif not bluetooth.enabled then
        return { "Bluetooth: off" }
    end
    local devices = util.sorted_by_name(bluetooth.connected_devices)
    local first = devices[1]
    if first then
        local battery = first.battery and string.format(" · Battery: %d%%", first.battery) or ""
        local name = first.name ~= "" and first.name or first.mac
        return {
            string.format("Bluetooth: connected (%d)", #devices),
            string.format("Top: %s%s", name, battery),
            #devices > 1 and string.format("Others: %d more", #devices - 1) or nil,
        }
    end
    local paired = #bluetooth.paired_devices
    return {
        "Bluetooth: on",
        bluetooth.discovering and "Discovering devices…"
        or paired > 0 and string.format("Paired: %d", paired) or "No devices connected",
    }
end

local bluetooth_tooltip = tooltip({
    slot = SLOT,
    lines = mantle.bluetooth:map(lines_of, { "Bluetooth: unavailable" }),
    actions = { "click for devices" },
})

return { indicator = bluetooth_module, tooltips = { bluetooth_tooltip } }

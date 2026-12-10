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
        return #(bluetooth.connected_devices or {}) > 0 and connected or on
    end, off)
end

local function open(rect)
    ui_state.toggle_panel(bluetooth_panel.kind, rect)
end

local bluetooth_module = icon_button(by_state(icons.bt_off, icons.bt_conn, icons.bt_on), nil, {
    slot = SLOT,
    accessible_name = "Bluetooth",
    on_buttons = { left = open, right = open, middle = open },
    selected = ui_state.panel_showing(bluetooth_panel.kind),
    flat = true,
    -- Powered with nothing connected is not news: it dims like off, and its glyph still differs.
    state = by_state("off", "on", "off"),
})

local function bluetooth_text_of(bluetooth)
    if bluetooth == nil or not bluetooth.available then
        return { text = "Bluetooth: unavailable", detail = "", secondary = "" }
    end
    if not bluetooth.enabled then
        return { text = "Bluetooth: off", detail = "", secondary = "" }
    end
    local devices = util.sorted_devices(bluetooth.connected_devices)
    local first = devices[1]
    local detail
    if first ~= nil then
        local battery = first.battery and string.format(" · Battery: %d%%", first.battery) or ""
        local name = first.name ~= nil and first.name ~= "" and first.name or first.mac or "?"
        detail = string.format("Top: %s%s", name, battery)
    elseif bluetooth.discovering then
        detail = "Discovering devices…"
    else
        local paired = #(bluetooth.paired_devices or {})
        detail = paired > 0 and string.format("Paired: %d", paired) or "No devices connected"
    end
    local secondary = ""
    if #devices > 1 then
        secondary = string.format("Others: %d more", #devices - 1)
    elseif #devices == 0 and bluetooth.discovering then
        secondary = "Scanning is active"
    end
    return {
        text = #devices > 0 and string.format("Bluetooth: connected (%d)", #devices) or "Bluetooth: on",
        detail = detail,
        secondary = secondary,
    }
end
local bluetooth_text = mantle.bluetooth:map(bluetooth_text_of, bluetooth_text_of())

local bluetooth_tooltip = tooltip({
    slot = SLOT,
    lines = bluetooth_text,
    actions = { "click for devices" },
})

return { indicator = bluetooth_module, tooltips = { bluetooth_tooltip } }

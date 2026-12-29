-- Hidden without KDE Connect, dim while it is stopped. Yellow for a phone waiting to pair, which times out on the
-- phone, and the battery's own colour once the phone runs low.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local battery_lib = require("lib.battery")
local button = require("modules.bar.button")
local tooltip = require("components.tooltip")
local ui_state = require("lib.ui_state")
local phone_panel = require("modules.bar.panels.phone_panel")

local SLOT = "phone"
local android = mantle.android_connect
local open = ui_state.panel_toggler(phone_panel.kind)

local function requested(state)
    return util.find(state.devices, function(device) return device.pairing_requested end) ~= nil
end

local function words(device)
    return device.battery and string.format("%s, %d%%", device.name, device.battery) or device.name
end

local SIGNAL = { [0] = "no signal", "weak signal", "fair signal", "good signal", "strong signal" }

local function lines_of(state)
    local devices = phone_panel.linked(state)
    local first = devices[1]
    if not state.available then
        return { "KDE Connect is not running", "Click to start it" }
    elseif requested(state) then
        return { "A phone wants to pair", "Click to answer" }
    elseif first == nil then
        return { "No phone", "Click to link one" }
    end
    local facts = {}
    if first.charging then facts[1] = "charging" end
    facts[#facts + 1] = first.signal_strength and SIGNAL[first.signal_strength]
    local others = util.map({ table.unpack(devices, 2) }, words)
    return { words(first), table.concat(util.concat({ util.humanize(table.concat(facts, ", ")) }, others), "\n") }
end

return {
    indicator = button.new {
        slot = SLOT,
        name = "Phone",
        glyph = android:map(function(state)
            local first = phone_panel.linked(state)[1]
            return first and first.charging and icons.phone_charging
                or (first or requested(state)) and icons.phone_link or icons.phone_link_off
        end, icons.phone_link_off),
        color = android:map(function(state)
            local first = phone_panel.linked(state)[1]
            return not state.available and theme.DIM or requested(state) and theme.YELLOW
                or first and first.battery and not first.charging and battery_lib.tint(first.battery) or theme.FG
        end, theme.FG),
        on = { left = open, right = open, middle = open },
        open = ui_state.panel_showing(phone_panel.kind),
        visible = phone_panel.usable,
    },
    tooltips = { tooltip { slot = SLOT, panel = phone_panel.kind, lines = android:map(lines_of, { "Phone" }) } },
}

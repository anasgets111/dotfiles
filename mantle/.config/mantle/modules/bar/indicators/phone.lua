-- Hidden while the KDE Connect daemon is absent. The ring is the first linked device's battery below 100%.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local icon_button = require("components.icon_button")
local tooltip = require("components.tooltip")
local ui_state = require("lib.ui_state")

-- A binary older than `android_connect` has no phone to show; the bar skips a nil indicator.
if not mantle.android_connect then
    return { tooltips = {} }
end
local phone_panel = require("modules.bar.panels.phone_panel")

local SLOT = "phone"
local android = mantle.android_connect

local function requested(state)
    return state ~= nil and util.find(state.devices or {}, function(device) return device.pairing_requested end) ~= nil
end

local function open(rect)
    ui_state.toggle_panel(phone_panel.kind, rect)
end

local first = android:map(function(state) return phone_panel.linked(state)[1] or false end, false)
local linked = first:map(function(device) return device ~= false end)
-- The first linked phone's charge, as a ring around the glyph; a full battery leaves it bare.
local charge = first:map(function(device)
    return device and device.battery and device.battery < 100 and device.battery or 0
end)
local charging = first:map(function(device) return device and device.charging == true end)
local RING = theme.control.sm
local LAP = math.pi * RING

-- The bolt says charging in shape, not only in the ring's colour.
local button = icon_button(computed({ charging, linked, android }, function(is_charging, is_linked, state)
    if is_charging then return icons.phone_charging end
    return (is_linked or requested(state)) and icons.phone_link or icons.phone_link_off
end, icons.phone_link_off), nil, {
    slot = SLOT,
    accessible_name = "Phone",
    on_buttons = { left = open, right = open, middle = open },
    selected = ui_state.panel_showing(phone_panel.kind),
    flat = true,
    state = util.choose(linked, "on", "off"),
    -- A waiting pairing request outranks everything, since it times out on the phone.
    foreground = computed({ android, linked }, function(state, is_linked)
        return requested(state) and theme.YELLOW or is_linked and theme.FG or theme.DIM
    end, theme.DIM),
})

local phone_module = rect {
    width = RING,
    height = RING,
    align_v = "center",
    visible = android:map(function(state)
        return state ~= nil and state.available
    end, false),
    children = {
        button,
        rect {
            width = RING,
            height = RING,
            radius = RING / 2,
            hittable = false,
            visible = charge:map(function(level) return level > 0 end),
            border_width = theme.border_width * 2,
            border_color = computed({ charge, charging }, function(level, plugged)
                return phone_panel.battery_colour(level, plugged, theme.FG)
            end),
            border_dash = charge:map(function(level)
                return { LAP * level / 100, LAP }
            end),
            animate = { border_dash = theme.animation_ms, border_color = theme.animation_ms },
        },
    },
}

local function phone_text_of(state)
    if state == nil then
        return { text = "Phone: initializing…", detail = "", secondary = "" }
    end
    local devices = phone_panel.linked(state)
    local first = devices[1]
    if first == nil then
        return {
            text = "Phone: none linked",
            detail = requested(state) and "Pairing request waiting" or "",
            secondary = "",
        }
    end
    local parts = {}
    if first.battery then
        parts[#parts + 1] = string.format("Battery: %d%%%s", first.battery, first.charging and " (charging)" or "")
    end
    if first.signal_strength then
        parts[#parts + 1] = string.format("Signal: %d/4", first.signal_strength)
    end
    return {
        text = first.name,
        detail = table.concat(parts, " · "),
        secondary = #devices > 1 and string.format("Others: %d more", #devices - 1) or "",
    }
end

local phone_tooltip = tooltip({
    slot = SLOT,
    lines = android:map(phone_text_of, phone_text_of()),
    actions = { "click for devices" },
})

return { indicator = phone_module, tooltips = { phone_tooltip } }

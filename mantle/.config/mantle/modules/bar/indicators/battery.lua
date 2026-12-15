local theme = require("config.theme")
local util = require("lib.util")
local cell = require("components.cell")
local glyph = require("components.glyph")
local tooltip = require("components.tooltip")
local icon_button = require("components.icon_button")
local ui_state = require("lib.ui_state")
local battery_panel = require("modules.bar.panels.battery_panel")

local SLOT = "battery"

-- UPower's names. `pending_charge` is every plug-in, and its charge-end threshold disagrees with
-- sysfs here, so neither pending state claims a charge limit.
local BATTERY_PHRASES = {
    charging = "charging",
    discharging = "discharging",
    empty = "empty",
    fully_charged = "full",
    pending_charge = "waiting to charge",
    pending_discharge = "waiting to discharge",
}

-- Colour marks low charge while draining; the glyph shows cable state. Plain ink otherwise, since a
-- normal charge is nothing to look at.
local function battery_color(battery)
    if battery == nil then
        return theme.FG
    elseif util.battery_at_most(battery, util.battery_thresholds.critical) then
        return theme.RED
    elseif util.battery_at_most(battery, util.battery_thresholds.low) then
        return theme.PEACH
    end
    return theme.FG
end
local ink = mantle.battery:map(battery_color, battery_color())

-- `pulse` marks a change and `computed` keeps only the rising edge, so unplugging does not flash.
-- The two-cycle flash lasts four `animation_fast_ms` in all.
local plugged = mantle.battery:map(function(battery)
    return battery.present and not util.battery_is_draining(battery.state)
end, false)
local plug_flash = computed({ pulse(plugged, theme.animation_fast_ms * 4), plugged }, function(fired, on)
    return fired and on
end)

local function open(rect)
    ui_state.toggle_panel(battery_panel.kind, rect)
end

local battery_module = icon_button(nil, nil, {
    slot = SLOT,
    accessible_name = "Battery",
    radius = theme.item_radius,
    selected = ui_state.panel_showing(battery_panel.kind),
    flat = true,
    on_buttons = { left = open, right = open },
    -- A desktop's UPower `DisplayDevice` answers `present = false`, and a percentage pill reporting
    -- no percentage is worse than none. The map holds false until the first snapshot.
    visible = mantle.battery:map(function(battery)
        return battery.present
    end, false),
    content = row {
        height = "fill",
        align_v = "center",
        spacing = theme.spacing.xs,
        padding = { left = theme.spacing.xs, right = theme.spacing.sm },
        children = {
            glyph(mantle.battery:map(util.battery_glyph, util.battery_glyph()), ink, theme.icon.md, {
                align_v = "center",
                font_variations = theme.symbol_axes.filled,
                animate = plug_flash:map(function(flashing)
                    return {
                        foreground = theme.animation_ms,
                        opacity = flashing and {
                            duration = theme.animation_fast_ms,
                            loops = 2,
                            keyframes = { 1, 0, { value = 1, duration = 0 }, 1 },
                        } or nil,
                    }
                end),
            }),
            cell(util.bold(util.label(mantle.battery, function(battery)
                return string.format("%d%%", battery.percent)
            end)), ink, theme.font.sm, { align_v = "center" }),
        },
    },
})

local battery_tooltip = tooltip({
    slot = SLOT,
    text = mantle.battery:map(function(battery)
        if battery.state == "fully_charged" then
            return "Fully charged"
        end
        local eta = util.battery_eta(battery)
        if eta ~= "" then
            return eta
        end
        local phrase = BATTERY_PHRASES[battery.state] or "state unknown"
        return phrase:sub(1, 1):upper() .. phrase:sub(2)
    end, "Battery unavailable"),
    detail = util.label(mantle.power, function(power)
        local parts = {}
        if power.on_battery ~= nil then
            parts[#parts + 1] = power.on_battery and "Power: Battery" or "Power: AC"
        end
        if power.active_profile ~= nil then
            parts[#parts + 1] = "PPD: " .. power.active_profile
        end
        return #parts > 0 and table.concat(parts, " · ") or "No power detail"
    end),
})

return { indicator = battery_module, tooltips = { battery_tooltip } }

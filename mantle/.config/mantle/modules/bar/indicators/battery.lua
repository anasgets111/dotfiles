local theme = require("config.theme")
local icons = require("config.icons")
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
local ink = mantle.battery:map(function(battery)
    return util.battery_at_most(battery, util.battery_thresholds.low) and util.battery_tint(battery.percent) or theme.FG
end, theme.FG)

-- `pulse` marks a change and `computed` keeps only the rising edge, so unplugging does not flash.
-- The two-cycle flash lasts four `animation_fast_ms` in all.
local plugged = mantle.battery:map(function(battery)
    return battery.present and not util.battery_is_draining(battery.state)
end, false)
local plug_flash = computed({ pulse(plugged, theme.animation_fast_ms * 4), plugged }, function(fired, on)
    return fired and on
end)

local open = ui_state.panel_toggler(battery_panel.kind)

local battery_module = icon_button(nil, nil, {
    slot = SLOT,
    accessible_name = "Battery",
    radius = theme.item_radius,
    selected = ui_state.panel_showing(battery_panel.kind),
    flat = true,
    on_buttons = { left = open, right = open },
    -- A desktop's UPower `DisplayDevice` answers `present = false`: the pill then stands for the first
    -- mouse or headset, without a percent, and hides when there is none.
    visible = mantle.battery:map(function(battery)
        return battery.present or #battery.peripherals > 0
    end, false),
    content = row {
        height = "fill",
        align_v = "center",
        spacing = theme.spacing.xs,
        padding = { left = theme.spacing.xs, right = theme.spacing.sm },
        children = {
            glyph(mantle.battery:map(function(battery)
                local device = not battery.present and battery.peripherals[1]
                return device and (icons.device[device.kind] or icons.device.generic) or util.battery_glyph(battery)
            end, util.battery_glyph()), ink, theme.icon.md, {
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
            end)), ink, theme.font.sm, {
                align_v = "center",
                visible = mantle.battery:map(function(battery) return battery.present end, false),
            }),
        },
    },
})

local battery_tooltip = tooltip({
    slot = SLOT,
    text = computed({ mantle.battery, battery_panel.charge_end }, function(battery, limit)
        if not battery.present then
            local parts = {}
            for _, device in ipairs(battery.peripherals) do
                parts[#parts + 1] = device.name .. " " .. battery_panel.charge_of(device)
            end
            return table.concat(parts, " · ")
        end
        if battery.state == "fully_charged" then
            return "Fully charged"
        end
        local eta = util.battery_eta(battery, limit)
        if eta ~= "" then
            return eta
        end
        return util.humanize(BATTERY_PHRASES[battery.state] or "state unknown")
    end, "Battery unavailable"),
    detail = util.label(mantle.power, function(power)
        if power.on_battery == nil then return "No power detail" end
        return power.on_battery and "Power: Battery" or "Power: AC"
    end),
})

return { indicator = battery_module, tooltips = { battery_tooltip } }

local theme = require("config.theme")
local util = require("lib.util")
local cell = require("components.cell")
local glyph = require("components.glyph")
local tooltip = require("components.tooltip")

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

-- `"2h 14m left"`, or `""`. UPower estimates one duration at a time, and neither while it learns
-- the rate, so an empty answer is ordinary in the first minute after a plug or a boot.
local function battery_eta(battery)
    local seconds = battery.time_to_empty or battery.time_to_full
    if not seconds then
        return ""
    end
    local suffix = battery.time_to_empty and "left" or "to full"
    local hours, minutes = seconds // 3600, seconds % 3600 // 60
    return hours > 0 and string.format("%dh %02dm %s", hours, minutes, suffix)
        or string.format("%dm %s", minutes, suffix)
end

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

local battery_module = row {
    height = theme.control.sm,
    align_v = "center",
    spacing = theme.spacing.xs,
    padding = { left = theme.spacing.xs, right = theme.spacing.sm },
    radius = theme.item_radius,
    hover = hover(SLOT),
    -- A desktop's UPower `DisplayDevice` answers `present = false`, and a percentage pill reporting
    -- no percentage is worse than none. The map holds false until the first snapshot.
    visible = mantle.battery:map(function(battery)
        return battery.present
    end, false),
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
}

local battery_tooltip = tooltip({
    slot = SLOT,
    text = mantle.battery:map(function(battery)
        if battery.state == "fully_charged" then
            return "Fully charged"
        end
        local eta = battery_eta(battery)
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

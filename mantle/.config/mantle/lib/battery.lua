-- What a battery reading means: the shared thresholds, tint, time left and glyph.
local icons = require("config.icons")
local theme = require("config.theme")

local battery = {}

function battery.is_draining(state)
    return state == "discharging" or state == "empty"
end

-- Shared percentages for the indicator, notifications and automatic suspend.
battery.thresholds = { low = 20, critical = 10, suspend = 8 }

-- Red at critical, yellow at low, else `normal`.
---@param normal? Color
function battery.tint(level, normal)
    return level <= battery.thresholds.critical and theme.RED
        or level <= battery.thresholds.low and theme.YELLOW or normal
end

-- Only draining batteries cross these thresholds, so 14% on the charger cannot turn red.
function battery.at_most(reading, percent)
    return reading ~= nil and reading.present and battery.is_draining(reading.state)
        and reading.percent <= percent
end

-- Green while it charges, as the phone's; low colours only while it drains.
function battery.ink(reading)
    return reading.state == "charging" and theme.GREEN
        or battery.at_most(reading, battery.thresholds.low) and battery.tint(reading.percent) or theme.FG
end

-- `"2 h 14 min left"`, or `""`. UPower estimates one duration at a time, and neither while it learns
-- the rate, so an empty answer is ordinary in the first minute after a plug or a boot. A battery held at
-- its limit still gets one, days long, from a stray trickle: only a real charge or drain counts. A charge
-- `limit` above the percent scales UPower's time to 100% down to it.
function battery.eta(reading, limit)
    local draining = battery.is_draining(reading.state)
    local seconds ---@type integer?
    if draining then
        seconds = reading.time_to_empty
    elseif reading.state == "charging" then
        seconds = reading.time_to_full
    end
    if not seconds then
        return ""
    end
    local suffix = draining and "left" or "to full"
    if not draining and limit and reading.percent < limit then
        seconds = math.ceil(seconds * (limit - reading.percent) / (100 - reading.percent))
        suffix = "to " .. limit .. "%"
    end
    local hours, minutes = seconds // 3600, seconds % 3600 // 60
    return hours > 0 and string.format("%d h %d min %s", hours, minutes, suffix)
        or string.format("%d min %s", minutes, suffix)
end

-- The percent each `icons.battery_charging` glyph draws.
local CHARGING_STEPS = { 20, 30, 50, 60, 80, 90, 100 }
function battery.glyph(reading)
    if reading == nil or not reading.present then
        return icons.battery_ac
    end
    -- A charge the limit holds gets the checked battery, a charging one its level with the bolt.
    if reading.state == "pending_charge" then
        return icons.battery_pending
    end
    if reading.state == "charging" or reading.state == "fully_charged" then
        for index, step in ipairs(CHARGING_STEPS) do
            if reading.percent <= step then return icons.battery_charging[index] end
        end
    end
    local bucket = math.floor(reading.percent / 20) + 1
    return icons.battery_levels[math.max(1, math.min(5, bucket))]
end

return battery

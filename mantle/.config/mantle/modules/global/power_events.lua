-- Battery side effects with no surface: charger OSD, low-battery toasts, brightness and suspend.
-- Each acts on a crossing; the first push (`previous == nil`) is not one.
local icons = require("config.icons")
local util = require("lib.util")
local osd = require("modules.osd.service")

local thresholds = util.battery_thresholds
-- A held battery drifts a percent and the firmware tops it up, ending each top-up in the same
-- `charging` to `pending_charge` step as reaching the limit, so the pause shows once per plug-in.
local pause_shown = state("battery_pause_shown", false)

local function notify(summary, body, critical)
    process.detach("notify-send",
        { "-a", "Battery", "-u", critical and "critical" or "normal", "-t", "5000", "-e", summary, body })
end

-- Mains state is `mantle.power` (UPower manager `OnBattery`), not the battery capability.
mantle.power:on_change(function(power, previous)
    if previous == nil or power.on_battery == nil or power.on_battery == previous.on_battery then
        return
    end
    local battery = mantle.battery:get()
    if not (battery and battery.present) then
        return
    end
    pause_shown:set(false)
    osd.show("battery", {
        glyph = power.on_battery and icons.battery_levels[2] or icons.battery_ac,
        text = power.on_battery and "Charger disconnected" or "Charger connected",
    })
    -- Two brightness levels, not dimming. Keyboard backlight has no capability for it.
    mantle.brightness:set(power.on_battery and 10 or 100)
end)

mantle.battery:on_change(function(battery, previous)
    if previous == nil or not battery.present then
        return
    end
    -- `charging` to `pending_charge` proves only that charging stopped (limit, weak charger or thermal
    -- pause), so the card says what, not why. `pending_charge` also follows `discharging` briefly at
    -- every plug-in; gating on leaving `charging` drops that, and a plug-in already at the limit.
    if battery.state == "pending_charge" and previous.state == "charging" and not pause_shown:get() then
        pause_shown:set(true)
        osd.show("battery", { glyph = icons.battery_pending, text = "Charging paused" })
    elseif previous.state == "charging" and battery.state ~= "charging"
        and (battery.state == "fully_charged"
            or battery.percent >= 100 and not util.battery_is_draining(battery.state)) then
        osd.show("battery", { glyph = icons.battery_charging[#icons.battery_charging], text = "Fully charged" })
    end
    -- Downward crossings; unplugging again at 15% reports `low` again.
    local function crossed(percent)
        return util.battery_at_most(battery, percent) and not util.battery_at_most(previous, percent)
    end
    if crossed(thresholds.low) then
        notify("Battery low", "Plug in soon", false)
    end
    if crossed(thresholds.critical) then
        notify("Battery critical", string.format("Suspends at %d%%", thresholds.suspend), true)
    end
    if crossed(thresholds.suspend) then
        process.detach("systemctl", { "suspend" })
    end
end)

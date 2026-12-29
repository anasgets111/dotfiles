-- Battery side effects with no surface: charger OSD, low-battery toasts, brightness and suspend.
-- Each acts on a crossing; the first push (`previous == nil`) is not one, nor is UPower coming back
-- from a restart, which first reads as no battery and no mains state.
local icons = require("config.icons")
local notifications = require("lib.notifications")
local util = require("lib.util")
local store = require("lib.store")
local battery_lib = require("lib.battery")
local osd = require("modules.osd.service")

local thresholds = battery_lib.thresholds
-- A held battery drifts a percent and the firmware tops it up, ending each top-up in the same `charging` to
-- `pending_charge` step as reaching the limit, so only a charge that gained this much announces its end.
local WORTH_TELLING = 5
-- The percent the current charge began at; 100 when that went unseen.
local charged_from = state("battery_charged_from", 100)

local function notify(summary, body, critical)
    local args = { "-a", "Battery", "-u", critical and "critical" or "normal", "-t", "5000", summary, body }
    -- A critical one retires to history, which leaves out transient ones.
    if not critical then
        table.insert(args, 1, "-e")
    end
    process.detach("notify-send", args)
end

-- `state`, so a reload cannot lose a suspend still to come.
local suspend_pending = state("battery_suspend_pending", false)
---@type TimerHandle?
local suspend_timer = nil

-- A minute to plug in: the crossing can be the first reading after a wake, or an unplug. logind
-- refuses while an app blocks sleep, so ask again each minute until it sleeps or charges.
local function suspend_soon(told)
    if suspend_timer then
        suspend_timer:cancel()
    end
    suspend_pending:set(true)
    local armed_at = os.time()
    suspend_timer = timer(60000, function()
        if not battery_lib.at_most(mantle.battery:get(), thresholds.suspend) then
            suspend_pending:set(false)
            return
        end
        -- The timer stands still during sleep, so after a wake only its last seconds would be left.
        if os.time() - armed_at > 90 then
            suspend_soon(told)
            return
        end
        process.capture("systemctl", { "suspend" }, function(_, code)
            if code == 0 then
                suspend_pending:set(false)
            elseif code then
                if not told then
                    notify("Could not suspend", "An app may be blocking sleep. Plug in now", true)
                end
                suspend_soon(true)
            end
        end)
    end)
end
if suspend_pending:get() then
    suspend_soon(false)
end

-- Mains state is `mantle.power` (UPower manager `OnBattery`), not the battery capability.
mantle.power:on_change(function(power, previous)
    if previous == nil or previous.on_battery == nil or power.on_battery == nil
        or power.on_battery == previous.on_battery then
        return
    end
    local battery = mantle.battery:get()
    if not (battery and battery.present) then
        return
    end
    if not power.on_battery then
        notifications.dismiss(util.filter((mantle.notifications:get() or {}).feed or {}, function(notification)
            return notification.app_name == "Battery"
        end))
        -- The battery can still read as draining for a moment after the charger goes in.
        if suspend_pending:get() then
            suspend_soon(false)
        end
    end
    osd.show("battery", {
        glyph = power.on_battery and icons.battery_levels[2] or icons.battery_ac,
        text = power.on_battery and "Charger disconnected" or "Charger connected",
    })
    -- Each source keeps the level it was left at.
    local brightness = mantle.brightness:get()
    if brightness then
        store:set(previous.on_battery and "brightness_battery" or "brightness_plugged", math.max(1, brightness.percent))
        mantle.brightness:set(store[power.on_battery and "brightness_battery" or "brightness_plugged"]:get())
    end
end)

mantle.battery:on_change(function(battery, previous)
    if previous == nil or not previous.present or not battery.present then
        return
    end
    if battery.state == "charging" and previous.state ~= "charging" then charged_from:set(previous.percent) end
    -- `charging` to `pending_charge` proves only that charging stopped (limit, weak charger or thermal
    -- pause), so the card says what, not why. `pending_charge` also follows `discharging` briefly at
    -- every plug-in; gating on leaving `charging` drops that, and a plug-in already at the limit.
    if battery.state == "pending_charge" and previous.state == "charging"
        and battery.percent - charged_from:get() >= WORTH_TELLING then
        osd.show("battery", { glyph = icons.battery_pending, text = "Charging paused" })
    elseif previous.state == "charging" and battery.state ~= "charging"
        and (battery.state == "fully_charged"
            or battery.percent >= 100 and not battery_lib.is_draining(battery.state)) then
        osd.show("battery", { glyph = icons.battery_charging[#icons.battery_charging], text = "Fully charged" })
    end
    -- Downward crossings; unplugging again at 15% reports `low` again.
    local function crossed(percent)
        return battery_lib.at_most(battery, percent) and not battery_lib.at_most(previous, percent)
    end
    if crossed(thresholds.low) then
        notify("Battery low", "Plug in soon", false)
    end
    if crossed(thresholds.critical) then
        notify("Battery critical", battery.percent <= thresholds.suspend and "Suspends in a minute"
            or string.format("Suspends at %d%%", thresholds.suspend), true)
    end
    if crossed(thresholds.suspend) then
        suspend_soon(false)
    end
end)

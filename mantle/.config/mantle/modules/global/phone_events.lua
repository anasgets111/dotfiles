-- Phone side effects with no surface: low-battery toasts and the pairing request's popup.
local battery_lib = require("lib.battery")

local android = mantle.android_connect

-- A downward crossing while draining, as `power_events.lua` warns for the laptop.
local function crossed(device, was, percent)
    return was ~= nil and was.battery ~= nil and device.battery ~= nil and not device.charging
        and device.battery <= percent and (was.battery > percent or was.charging == true)
end

local function warn_battery(device, was)
    local critical = crossed(device, was, battery_lib.thresholds.critical)
    if critical or crossed(device, was, battery_lib.thresholds.low) then
        process.detach("notify-send", {
            "-a", "KDE Connect", "-i", "phone", "-u", critical and "critical" or "normal", "-t", "5000", "-e", "--",
            device.name .. (critical and " battery critical" or " battery low"),
            string.format("%d%% left", device.battery),
        })
    end
end

-- Pairing popups by device: `true` until `notify-send` prints the popup's id.
local popups = {}

-- The daemon posts nothing for an incoming request, which lapses in 30 s, so the shell does. `-p`
-- prints the popup's id before the chosen action, so an answer given elsewhere withdraws it.
local function ask_to_pair(id, name)
    popups[id] = true
    process.run("notify-send", {
        "-a", "KDE Connect", "-i", "phone", "-e", "-t", "30000", "-p",
        -- `--`: the device picks its name, which could otherwise pass options and relabel Accept.
        "-A", "accept=Accept", "-A", "reject=Decline", "--",
        name .. " wants to pair", "Accept only a device you are pairing right now",
    }, function(line)
        if tonumber(line) then
            popups[id] = tonumber(line)
        elseif line == "accept" then
            android:accept_pairing(id)
        elseif line == "reject" then
            android:reject_pairing(id)
        end
    end, function() end)
end

android:on_change(function(state, previous)
    local before = {}
    for _, device in ipairs(previous and previous.devices or {}) do
        before[device.id] = device
    end
    local requested = {}
    for _, device in ipairs(state.devices) do
        warn_battery(device, before[device.id])
        if device.pairing_requested then
            requested[device.id] = true
            if popups[device.id] == nil then ask_to_pair(device.id, device.name) end
        end
    end
    for id, popup in pairs(popups) do
        if not requested[id] then
            popups[id] = nil
            if popup ~= true then
                mantle.notifications:dismiss(popup)
            end
        end
    end
end)

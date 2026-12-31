-- Airplane mode: every radio of the computer off at once, by this switch or by a key. rfkill says whether it is on, so
-- turning one radio back on ends it and leaves the others off.
local icons = require("config.icons")
local util = require("lib.util")
local store = require("lib.store")
local actions = require("lib.actions")

local M = {}

--- Every radio is off. With only one, that is its own switch and not airplane mode.
function M.is_on(radio)
    return #radio.radios > 1
        and not util.find(radio.radios, function(one) return not (one.soft_blocked or one.hard_blocked) end)
end

M.available = mantle.radio:map(function(radio) return #radio.radios > 1 end, false)
M.on = mantle.radio:map(M.is_on, false)
--- A switch on the computer's case, which nothing here can undo.
M.held = mantle.radio:map(function(radio)
    return M.is_on(radio) and util.find(radio.radios, function(one) return one.hard_blocked end) ~= nil
end, false)

-- How long BlueZ and NetworkManager may take to follow the radios.
local SETTLE_SECONDS = 5
local ended = { at = -SETTLE_SECONDS, kept_off = {} }
-- Until when Bluetooth goes off again as soon as it comes on, since BlueZ turns itself on when the block goes.
local bluetooth_off_until = state("airplane_bluetooth_off_until", 0)

--- Turning it off brings back what was on before.
---@param on boolean
function M.set(on)
    local now = mantle.clock:now()
    if on then
        bluetooth_off_until:set(0)
        local network, bluetooth = mantle.network:get(), mantle.bluetooth:get()
        -- Straight off and on again, they do not say yet what was on.
        store:set("airplane_kept_off", now - ended.at < SETTLE_SECONDS and ended.kept_off or {
            wlan = network ~= nil and not network.wifi_enabled,
            bluetooth = bluetooth ~= nil and not bluetooth.enabled,
        })
        return mantle.radio:set_all_blocked(true)
    end
    local kept_off = store.airplane_kept_off:get()
    ended = { at = now, kept_off = kept_off }
    if kept_off.bluetooth then bluetooth_off_until:set(now + SETTLE_SECONDS) end
    for _, one in ipairs((mantle.radio:get() or { radios = {} }).radios) do
        -- Wi-Fi's own switch is this same block.
        if one.kind ~= "wlan" or not kept_off.wlan then mantle.radio:set_blocked(one.kind, false) end
    end
end

mantle.bluetooth:on_change(function(bluetooth)
    if bluetooth.enabled and mantle.clock:now() < bluetooth_off_until:get() then
        bluetooth_off_until:set(0)
        mantle.bluetooth:set_enabled(false)
    end
end)

-- A key may be the next to turn it on, which keeps no list. The first push covers an end the shell did not see.
mantle.radio:on_change(function(radio, previous)
    if not M.is_on(radio) and (not previous or M.is_on(previous)) and next(store.airplane_kept_off:get()) then
        store:set("airplane_kept_off", {})
    end
end)

actions.add {
    id = "airplane",
    name = "Airplane mode",
    icon = icons.airplane,
    group = "Switches",
    at = 3,
    words = "aeroplane, plane, flight mode, radios",
    visible = M.available,
    on = M.on,
    verb = function() return M.on:get() and "Turn off" or "Turn on" end,
    run = function()
        if M.held:get() then return "A switch on your computer keeps it on" end
        local on = not M.on:get()
        M.set(on)
        return on and "Airplane mode on" or "Airplane mode off"
    end,
}

return M

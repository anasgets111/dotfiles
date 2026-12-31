-- Bluetooth's switch, for the panel and the launcher.
local util = require("lib.util")

-- The engine starts a capability at its first read.
mantle.radio:get()

local M = {}

--- BlueZ refuses to power a radio that an airplane key blocks, so on lifts the block first.
function M.set_enabled(on)
    local radio = mantle.radio:get()
    if on and radio and util.find(radio.radios, function(one) return one.kind == "bluetooth" and one.soft_blocked end) then
        mantle.radio:set_blocked("bluetooth", false)
        -- BlueZ hears of it a moment later.
        timer(500, function() mantle.bluetooth:set_enabled(true) end)
    else
        mantle.bluetooth:set_enabled(on)
    end
end

return M

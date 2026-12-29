-- asusd's platform profiles and charge limit over D-Bus, which an ASUS laptop's user may change
-- without root. `asusd.state` is `false` while asusd is off the system bus, so callers fall back to
-- UPower and power-profiles-daemon.
local asusd = {}

local SERVICE, PATH, IFACE = "xyz.ljones.Asusd", "/xyz/ljones", "xyz.ljones.Platform"
local FIELDS = { "PlatformProfile", "PlatformProfileChoices", "PlatformProfileOnAc", "PlatformProfileOnBattery",
    "ChargeControlEndThreshold" }
-- rog-platform's `PlatformProfile` numbers, and the bar order, coolest first.
local NAMES = { [0] = "balanced", [1] = "performance", [2] = "quiet", [3] = "low-power" }
local NUMBERS = { balanced = 0, performance = 1, quiet = 2, ["low-power"] = 3 }
local ORDER = { ["low-power"] = 1, quiet = 2, balanced = 3, performance = 4 }

-- `charge_end` is the limit asusd keeps, which `full_once` lifts to 100% for one charge.
---@type StateSignal<false|{ profile: string, profiles: string[], profile_ac: string, profile_battery: string, charge_end: integer, full_once: boolean }>
asusd.state = state("asusd", false)
asusd.available = asusd.state:map(function(asus) return asus ~= false end)

-- `busctl get-property` prints one `<signature> <values…>` line per property; an array leads with its length.
local function read()
    process.capture("busctl", { "--system", "get-property", SERVICE, PATH, IFACE, table.unpack(FIELDS) },
        function(out, code)
            local lines = {}
            for line in (code == 0 and out or ""):gmatch("[^\n]+") do
                local numbers = {}
                for number in line:gmatch("%s(%d+)") do numbers[#numbers + 1] = tonumber(number) end
                lines[#lines + 1] = numbers
            end
            if #lines ~= #FIELDS then
                asusd.state:set(false)
                return
            end
            local profiles = {}
            for index = 2, #lines[2] do profiles[#profiles + 1] = NAMES[lines[2][index]] end
            table.sort(profiles, function(left, right) return ORDER[left] < ORDER[right] end)
            -- A one-shot charge sets the limit to 100 and keeps the one it restores only in the config.
            file.read("/etc/asusd/asusd.ron", function(text)
                local base = tonumber(text and text:match("base_charge_control_end_threshold:%s*(%d+)"))
                local full_once = lines[5][1] == 100 and base ~= nil and base < 100
                asusd.state:set({
                    profile = NAMES[lines[1][1]],
                    profiles = profiles,
                    profile_ac = NAMES[lines[3][1]],
                    profile_battery = NAMES[lines[4][1]],
                    charge_end = full_once and base or lines[5][1],
                    full_once = full_once,
                })
            end)
        end)
end

local function set(property, signature, value)
    process.capture("busctl", { "--system", "set-property", SERVICE, PATH, IFACE, property, signature, value },
        function() end)
end

-- The one asusd restores on this power source, and the profile now unless `in_use` is false.
---@param in_use? boolean
function asusd.set_profile(name, on_battery, in_use)
    local number = NUMBERS[name]
    if not number then return end
    if in_use ~= false then set("PlatformProfile", "u", number) end
    set(on_battery and "PlatformProfileOnBattery" or "PlatformProfileOnAc", "u", number)
end

function asusd.set_charge_end(percent)
    set("ChargeControlEndThreshold", "y", percent)
end

-- Charges to 100% once, then asusd restores the limit. It signals no change, so read it back.
function asusd.charge_full_once()
    process.capture("busctl", { "--system", "call", SERVICE, PATH, IFACE, "OneShotFullCharge" }, read)
end

-- Only where asusctl is installed: each change asusd signals, and asusd joining or leaving the bus,
-- re-reads everything. asusd is not bus-activatable, so the monitor waits for it to start.
file.read("/usr/lib/systemd/system/asusd.service", function(unit)
    if not unit then return end
    read()
    process.run("gdbus", { "monitor", "--system", "--dest", SERVICE, "--object-path", PATH }, function(line)
        if line:find("does not have an owner", 1, true) then
            asusd.state:set(false)
        elseif line:find("is owned by", 1, true) or line:find("PlatformProfile", 1, true)
            or line:find("ChargeControlEndThreshold", 1, true) then
            read()
        end
    end, function() end)
end)

return asusd

-- The charge and what it is doing, the power mode, the charge limit, health, and the batteries of mice and
-- headsets. asusd owns the mode and limit on an ASUS laptop; without it they come from
-- power-profiles-daemon and UPower.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local battery_lib = require("lib.battery")
local asusd = require("lib.asusd")
local ui_state = require("lib.ui_state")
local settings = require("lib.settings")
local actions = require("lib.actions")
local cell = require("components.cell")
local hero = require("components.hero")
local toggle = require("components.toggle")
local segmented = require("components.segmented")
local panel_row = require("components.panel_row")
local panel_header = require("components.panel_header")
local action_button = require("components.action_button")
local reveal = require("components.reveal")
local section_header = require("components.section_header")

local KIND = "battery"
local LIMITS = { 60, 80, 100 }

local on_battery = mantle.power:map(function(power) return power.on_battery == true end, false)
local full_once_on = asusd.state:map(function(asus) return asus ~= false and asus.full_once end)

-- The percent this charge stops at, `nil` without a limit or during a one-shot full charge.
local charge_end = computed({ asusd.state, mantle.battery }, function(asus, battery)
    if asus then
        return not asus.full_once and asus.charge_end < 100 and asus.charge_end or nil
    end
    local threshold = battery.charge_threshold
    return threshold and threshold.enabled and threshold["end"] < 100 and threshold["end"] or nil
end)

-- ## Charge
local present = mantle.battery:map(function(battery) return battery.present end, false)

local doing = computed({ mantle.battery, charge_end, full_once_on }, function(battery, limit, once)
    local eta = battery_lib.eta(battery, limit)
    if battery.state == "fully_charged" then
        return "Full"
    elseif battery.state == "pending_charge" then
        return limit and battery.percent >= limit - 5 and "Stops at " .. limit .. "%" or "Not charging"
    elseif battery.state == "charging" then
        if once and eta == "" then return "Charging to 100%" end
        if limit and battery.percent >= limit or eta == "" then
            return limit and "Charging to " .. limit .. "%" or "Charging"
        end
        return util.humanize(eta)
    end
    -- `unknown` and `pending_discharge` claim neither.
    return eta ~= "" and eta or battery_lib.is_draining(battery.state) and "Draining"
        or battery.state == "pending_discharge" and "Not charging" or "State unknown"
end, "")

local supply = computed({ mantle.power, mantle.battery }, function(power, battery)
    local watts = power.energy_rate
    local parts = {}
    -- A weak charger is plugged in while the battery drains.
    if power.on_battery ~= nil then
        parts[1] = power.on_battery and "On battery" or "Plugged in"
    end
    if watts and watts >= 0.5 and battery.state ~= "pending_charge" then
        parts[#parts + 1] = string.format("%.1f W", watts)
    end
    return table.concat(parts, ", ")
end, "")

local ink = mantle.battery:map(battery_lib.ink, theme.FG)

local charge = column {
    width = "fill",
    visible = present,
    children = {
        hero {
            number = mantle.battery:map(function(battery) return battery.percent .. "%" end, "--"),
            number_color = ink,
            title = doing,
            detail = supply,
            bottom = theme.spacing.md,
        },
        rect {
            width = "fill",
            height = theme.control.sm,
            radius = theme.radius.sm,
            clip = "rounded",
            background = theme.TRACK,
            children = {
                rect {
                    width = mantle.battery:map(function(battery) return battery.percent .. "%" end, "0%"),
                    height = "fill",
                    radius = theme.radius.sm,
                    background = ink,
                    animate = { width = theme.motion.resize },
                },
                -- A mark where charging stops, which reads on the fill and off it.
                row {
                    width = "fill",
                    height = "fill",
                    visible = charge_end:map(function(limit) return limit ~= nil and limit ~= false end),
                    children = {
                        rect {
                            width = charge_end:map(function(limit) return util.percent((limit or 0) / 100) end),
                            animate = { width = theme.motion.plate },
                        },
                        rect {
                            width = 2,
                            height = "fill",
                            background = computed({ mantle.battery, charge_end }, function(battery, limit)
                                return theme.with_opacity(battery.percent > (limit or 0) and theme.BG or theme.FG,
                                    theme.opacity.disabled)
                            end),
                        },
                    },
                },
            },
        },
    },
}

-- ## Power mode
-- asusd's profiles on an ASUS laptop, else power-profiles-daemon's.
local profiles = computed({ asusd.state, mantle.power }, function(asus, power)
    return asus and asus.profiles or power.profiles or {}
end, {})
local profile = computed({ asusd.state, mantle.power }, function(asus, power)
    return asus and asus.profile or power.active_profile
end)
local function set_profile(name)
    if asusd.state:get() then
        asusd.set_profile(name, on_battery:get())
    else
        mantle.power:set_profile(name)
    end
end

local function next_profile() return util.following(profiles:get(), profile:get()) end
actions.add {
    id = "power-mode",
    name = "Power mode",
    icon = icons.tune,
    group = "System",
    at = 2,
    words = "performance, quiet, balanced, power saver",
    visible = profiles:map(function(names) return #names > 1 end),
    value = profile:map(function(name) return name and util.humanize(name) or "" end),
    verb = function() return "Change to " .. util.humanize(next_profile() or "") end,
    run = function()
        local name = next_profile()
        set_profile(name)
        return "Power mode: " .. util.humanize(name)
    end,
}

local mode = column {
    width = "fill",
    visible = profiles:map(function(names) return #names > 0 end),
    children = {
        section_header("Power mode", { top = util.choose(present, theme.spacing.xl, 0) }),
        segmented {
            slot = "battery-profile",
            options = profiles,
            value = profile,
            format = util.humanize,
            on_select = set_profile,
        },
        -- asusd keeps one profile per power source and restores it on a plug or unplug.
        rect {
            padding = { top = theme.spacing.sm, bottom = theme.spacing.sm },
            visible = asusd.available,
            children = { cell(computed({ asusd.state, on_battery }, function(asus, battery)
                if not asus then return "" end
                local other = battery and asus.profile_ac or asus.profile_battery
                return (other == asus.profile and "Stays on " or "Changes to ") .. util.humanize(other)
                    .. (battery and " when plugged in" or " on battery")
            end), theme.DIM, theme.font.xs) },
        },
    },
}

-- ## Charge limit
local asusd_limit = panel_row {
    icon = icons.charge_limit,
    title = "Charge limit",
    trailing = segmented {
        slot = "battery-limit",
        width = theme.battery_limit_width,
        -- A limit set elsewhere, such as 75 by `asusctl`, joins the bar instead of selecting nothing.
        options = asusd.state:map(function(asus)
            local options = { table.unpack(LIMITS) }
            if asus and not util.find(options, function(value) return value == asus.charge_end end) then
                options[#options + 1] = asus.charge_end
                table.sort(options)
            end
            return options
        end),
        value = asusd.state:map(function(asus) return asus and asus.charge_end end),
        format = function(value) return value == 100 and "Full" or value .. "%" end,
        on_select = asusd.set_charge_end,
    },
}

local upower_limit = panel_row {
    icon = icons.charge_limit,
    title = "Charge limit",
    subtitle = util.label(mantle.battery, function(battery)
        local threshold = battery.charge_threshold
        return string.format("Stops at %d%%, resumes below %d%%", threshold["end"], threshold.start)
    end),
    trailing = toggle(mantle.battery:map(function(battery)
        return battery.charge_threshold ~= nil and battery.charge_threshold.enabled
    end, false), function(on)
        mantle.battery:enable_charge_threshold(on)
    end, "battery-limit-upower"),
    visible = computed({ asusd.available, mantle.battery }, function(asus, battery)
        return not asus and battery.charge_threshold ~= nil and battery.charge_threshold.supported
    end, false),
}

local full_once = panel_row {
    icon = icons.charge_full,
    title = "Charge to full once",
    trailing = rect {
        children = full_once_on:map(function(on)
            return { on and action_button("Cancel", function()
                local asus = asusd.state:get()
                if asus then asusd.set_charge_end(asus.charge_end) end
            end, "battery-full-once-cancel", { tone = "selected" })
            or action_button("Start", asusd.charge_full_once, "battery-full-once") }
        end),
    },
}
local full_once_offered = computed({ asusd.state, on_battery }, function(asus, battery)
    return asus ~= false and asus.charge_end < 100 and (asus.full_once or not battery)
end)

-- ## Health
-- Cycles and capacity in Wh are not in UPower's payload. `energy_*` is in µWh.
-- ponytail: reads the first `BAT*` only; a second battery's cycles go unshown.
local wear = state("battery_wear", "")
local function read_wear()
    process.capture("sh", { "-c", "b=$(ls -d /sys/class/power_supply/BAT* | head -n 1);"
        .. " for f in cycle_count energy_full energy_full_design; do cat \"$b/$f\" 2>/dev/null || echo; done" },
        function(out)
            local cycles, full, design = (out or ""):match("^(%d*)\n(%d*)\n(%d*)")
            local parts = {}
            if full and full ~= "" and design ~= "" then
                parts[1] = string.format("%.1f of %.1f Wh", tonumber(full) / 1e6, tonumber(design) / 1e6)
            end
            if cycles and tonumber(cycles) and tonumber(cycles) > 0 then
                parts[#parts + 1] = cycles .. " cycles"
            end
            wear:set(table.concat(parts, ", "))
        end)
end
read_wear()
ui_state.panel_showing(KIND):on_change(function(open)
    if open then read_wear() end
end)

local health = panel_row {
    icon = icons.battery_health,
    title = "Health",
    subtitle = wear,
    value = util.label(mantle.battery, function(battery) return battery.health .. "%" end),
    visible = mantle.battery:map(function(battery) return battery.health ~= nil end, false),
}

-- ## Devices
local peripherals = mantle.battery:map(function(battery) return battery.peripherals end, {})

-- The percent, or the coarse level some devices report instead.
local function charge_of(device)
    return device.percent and device.percent .. "%" or util.humanize(device.level or "")
end

-- Green while it charges, coloured when low.
local LEVELS = { critical = battery_lib.thresholds.critical, low = battery_lib.thresholds.low }
local function percent_of(device) return device.percent or LEVELS[device.level] end
local function charge_ink(device)
    local percent = percent_of(device)
    return device.state == "charging" and theme.GREEN or percent and battery_lib.tint(percent) or nil
end

local devices = column {
    width = "fill",
    visible = peripherals:map(function(items) return #items > 0 end),
    children = {
        section_header("Devices", { top = computed({ present, profiles }, function(own, names)
            return (own or #names > 0) and theme.spacing.xl or 0
        end) }),
        list {
            width = "fill",
            items = peripherals,
            each = function(device)
                return panel_row {
                    icon = icons.device[device.kind] or icons.device.generic,
                    title = device.name,
                    value = charge_of(device) .. (device.state == "charging" and ", charging" or ""),
                    value_color = charge_ink(device),
                }
            end,
            key = function(device) return device.id end,
        },
    },
}

-- One for each thing the panel can be called, since a search is prepared with its names.
for at, name in ipairs({ "Battery", "Power mode and devices", "Devices" }) do
    actions.add {
        id = "battery-" .. at,
        name = name,
        icon = icons.battery_levels[5],
        group = "",
        at = 2,
        kind = "panel",
        words = "battery, charge, battery health, mouse, headset",
        visible = util.is(settings.battery_name, name),
        run = function() ui_state.open_from_bar(KIND) end,
    }
end

-- The last battery went, and its button with it.
settings.battery_name:on_change(function(name)
    if name == "" and ui_state.panel_is(KIND) then ui_state.close_panel() end
end)

return {
    kind = KIND,
    spacing = 0,
    charge_end = charge_end,
    charge_of = charge_of,
    charge_ink = charge_ink,
    -- The device nearest to empty, or nil.
    lowest = peripherals:map(function(items)
        local found
        for _, device in ipairs(items) do
            if not found or (percent_of(device) or 100) < (percent_of(found) or 100) then found = device end
        end
        return found
    end),
    body = {
        panel_header { title = settings.battery_name, bottom = theme.spacing.lg },
        charge,
        mode,
        column {
            width = "fill",
            margin = { top = theme.spacing.xs },
            children = {
                reveal(asusd_limit, full_once, full_once_offered,
                    { slot = "battery-full-once", spacing = 0, visible = asusd.available }),
                upower_limit,
                health,
            },
        },
        devices,
        panel_row {
            slot = "battery-settings",
            icon = icons.settings,
            title = "Sleep and power settings",
            chevron = true,
            top = theme.spacing.xs,
            foot = true,
            on_activate = function() settings.toggle("sleep") end,
        },
    },
}

-- Charge, the power profile and charge limit, health, and peripheral batteries. asusd owns the
-- profile and limit on an ASUS laptop; without it they come from power-profiles-daemon and UPower.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local asusd = require("lib.asusd")
local ui_state = require("lib.ui_state")
local cell = require("components.cell")
local meter = require("components.meter")
local toggle = require("components.toggle")
local segmented = require("components.segmented")
local panel_row = require("components.panel_row")
local panel_header = require("components.panel_header")
local action_button = require("components.action_button")
local section_header = require("components.section_header")
local connection_card = require("components.connection_card")

local KIND = "battery"
local LIMITS = { 60, 80, 100 }
local PROFILE_LABELS = {
    ["low-power"] = "Low power",
    ["power-saver"] = "Power saver",
    quiet = "Quiet",
    balanced = "Balanced",
    performance = "Performance",
}

local function profile_label(name)
    return PROFILE_LABELS[name] or tostring(name)
end

local on_battery = mantle.power:map(function(power) return power.on_battery == true end, false)

-- The percent this charge stops at, `nil` without a limit or during a one-shot full charge.
local charge_end = computed({ asusd.state, mantle.battery }, function(asus, battery)
    if asus then
        return not asus.full_once and asus.charge_end < 100 and asus.charge_end or nil
    end
    local threshold = battery and battery.charge_threshold
    return threshold and threshold.enabled and threshold["end"] < 100 and threshold["end"] or nil
end)

-- What the battery is doing; the card shows the percent.
local function state_line(battery, limit)
    local eta = util.battery_eta(battery)
    if not battery.present then
        return "No battery"
    elseif battery.state == "fully_charged" then
        return "Full"
    elseif battery.state == "pending_charge" then
        return limit and battery.percent >= limit - 5 and "Held at " .. limit .. "%" or "Not charging"
    elseif battery.state == "charging" then
        -- UPower times the charge to 100%; scale its estimate to the limit.
        local seconds = battery.time_to_full
        if limit and seconds and battery.percent < limit then
            local minutes = math.ceil(seconds * (limit - battery.percent) / (100 - battery.percent) / 60)
            return string.format("Charging · %s to %d%%",
                minutes >= 60 and string.format("%dh %02dm", minutes // 60, minutes % 60) or minutes .. "m", limit)
        elseif limit then
            return "Charging to " .. limit .. "%"
        end
        return eta ~= "" and "Charging · " .. eta or "Charging"
    end
    return eta ~= "" and eta or "On battery"
end

-- ## Profiles
local profiles = computed({ asusd.state, mantle.power }, function(asus, power)
    return asus and asus.profiles or power and power.profiles or {}
end, {})

local profile_bar = column {
    width = "fill",
    spacing = theme.spacing.xs,
    visible = profiles:map(function(names) return #names > 0 end),
    children = {
        segmented {
            slot = "battery-profile",
            options = profiles,
            value = computed({ asusd.state, mantle.power }, function(asus, power)
                return asus and asus.profile or power and power.active_profile
            end),
            format = profile_label,
            on_select = function(name)
                if asusd.state:get() then
                    asusd.set_profile(name, on_battery:get())
                else
                    mantle.power:set_profile(name)
                end
            end,
        },
        -- asusd keeps one profile per power source and restores it on a plug or unplug.
        cell(computed({ asusd.state, on_battery }, function(asus, battery)
            if not asus then return "" end
            return battery and "Applies on battery · AC uses " .. profile_label(asus.profile_ac)
                or "Applies on AC · battery uses " .. profile_label(asus.profile_battery)
        end), theme.DIM, theme.font.xs, {
            visible = asusd.state:map(function(asus) return asus ~= false end),
            align = "start",
        }),
    },
}

-- ## Charge
local function percent_of(battery) return battery.present and battery.percent or 0 end

local rate = computed({ mantle.power, mantle.battery }, function(power, battery)
    local watts = power and power.energy_rate
    if not watts or watts < 0.5 or not battery or battery.state == "pending_charge" then return "" end
    return string.format("%.1f W %s", watts, util.battery_is_draining(battery.state) and "out" or "in")
end, "")

local charge_card = connection_card.frame(true, {
    padding = theme.spacing.md,
    spacing = theme.spacing.sm,
    children = {
        row {
            width = "fill",
            align_v = "center",
            children = {
                cell(util.bold(util.label(mantle.battery, function(battery) return percent_of(battery) .. "%" end)),
                    theme.FG, theme.font.xxl, { width = "fill" }),
                cell(rate, theme.DIM, theme.font.xs, { align = "end" }),
            },
        },
        -- The limit's tick over the bar.
        rect {
            width = "fill",
            height = theme.meter_height * 3,
            children = {
                rect {
                    width = "fill",
                    align_v = "center",
                    children = {
                        meter(mantle.battery, percent_of, mantle.battery:map(function(battery)
                            return util.battery_at_most(battery, util.battery_thresholds.low)
                                and util.battery_tint(battery.percent, theme.ACCENT) or theme.ACCENT
                        end, theme.ACCENT)),
                    },
                },
                row {
                    width = "fill",
                    height = "fill",
                    visible = charge_end:map(function(limit) return limit ~= nil end),
                    children = {
                        rect { width = charge_end:map(function(limit) return (limit or 0) .. "%" end) },
                        rect { width = theme.border_width * 2, height = "fill", radius = theme.border_width, background = theme.FG },
                    },
                },
            },
        },
        -- The limit's number ends at its tick.
        rect {
            width = charge_end:map(function(limit) return (limit or 0) .. "%" end),
            visible = charge_end:map(function(limit) return limit ~= nil end),
            children = {
                cell(charge_end:map(function(limit) return limit and "limit " .. limit .. "%" or "" end), theme.DIM,
                    theme.font.xs, { align = "end" }),
            },
        },
    },
})

-- ## Charging
local asusd_limit = panel_row {
    icon = icons.charge_limit,
    title = util.bold("Charge limit"),
    subtitle = asusd.state:map(function(asus)
        return asus and asus.charge_end < 100 and "Less battery wear" or "Charges to 100% every time"
    end),
    trailing = segmented {
        slot = "battery-limit",
        height = theme.control.sm,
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
        format = function(value) return value == 100 and "Full" or tostring(value) end,
        on_select = asusd.set_charge_end,
    },
    visible = asusd.state:map(function(asus) return asus ~= false end),
}

local upower_limit = panel_row {
    icon = icons.charge_limit,
    title = util.bold("Charge limit"),
    subtitle = util.label(mantle.battery, function(battery)
        local threshold = battery.charge_threshold
        return string.format("Stops at %d%%, resumes below %d%%", threshold["end"], threshold.start)
    end),
    trailing = toggle(mantle.battery, function(battery)
        return battery.charge_threshold and battery.charge_threshold.enabled
    end, function(on)
        mantle.battery:enable_charge_threshold(on)
    end, "battery-limit-upower"),
    visible = computed({ asusd.state, mantle.battery }, function(asus, battery)
        return not asus and battery ~= nil and battery.charge_threshold ~= nil and battery.charge_threshold.supported
    end, false),
}

local full_once_on = asusd.state:map(function(asus) return asus ~= false and asus.full_once end)

local full_once = panel_row {
    icon = icons.charge_full,
    title = util.bold("Full charge once"),
    subtitle = computed({ asusd.state, full_once_on }, function(asus, on)
        local back = asus and asus.charge_end or 100
        return on and "Charging to 100%, then back to " .. back .. "%" or "Lifts the limit for one charge"
    end),
    trailing = row {
        children = {
            action_button("Charge", asusd.charge_full_once, "battery-full-once",
                { height = theme.control.sm, visible = full_once_on:map(function(on) return not on end) }),
            action_button("Cancel", function()
                local asus = asusd.state:get()
                if asus then asusd.set_charge_end(asus.charge_end) end
            end, "battery-full-once-cancel", { tone = "text", height = theme.control.sm, visible = full_once_on }),
        },
    },
    visible = asusd.state:map(function(asus) return asus ~= false and asus.charge_end < 100 end),
}

local charging = column {
    width = "fill",
    visible = computed({ asusd.state, mantle.battery }, function(asus, battery)
        return asus ~= false or battery ~= nil and battery.charge_threshold ~= nil
            and battery.charge_threshold.supported
    end, false),
    children = { section_header("charging"), asusd_limit, upower_limit, full_once },
}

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
            wear:set(table.concat(parts, " · "))
        end)
end
read_wear()
ui_state.panel_showing(KIND):on_change(function(open)
    if open then read_wear() end
end)

local health = column {
    width = "fill",
    visible = mantle.battery:map(function(battery) return battery.health ~= nil end, false),
    children = {
        section_header("health"),
        panel_row {
            icon = icons.battery_health,
            title = util.bold(util.label(mantle.battery, function(battery)
                return battery.health .. "% of design capacity"
            end)),
            subtitle = wear,
        },
    },
}

-- ## Devices
local peripherals = mantle.battery:map(function(battery) return battery.peripherals end, {})

local function peripheral_row(device)
    local kind = device.kind:gsub("-", " ")
    return panel_row {
        icon = icons.device[device.kind] or icons.device.generic,
        title = device.name,
        subtitle = kind:sub(1, 1):upper() .. kind:sub(2) .. (device.state == "charging" and " · charging" or ""),
        trailing = cell(util.bold(device.percent and device.percent .. "%" or device.level or ""), theme.FG,
            theme.font.sm, { align_v = "center" }),
    }
end

local devices = column {
    width = "fill",
    visible = peripherals:map(function(items) return #items > 0 end),
    children = {
        section_header("devices"),
        list {
            width = "fill",
            items = peripherals,
            each = peripheral_row,
            key = function(device) return device.id end,
        },
    },
}

local body = {
    panel_header {
        title = "Battery",
        icon = mantle.battery:map(util.battery_glyph, util.battery_glyph()),
        subtitle = computed({ mantle.battery, charge_end }, function(battery, limit)
            return battery and state_line(battery, limit) or "--"
        end, "--"),
    },
    profile_bar,
    charge_card,
    charging,
    health,
    devices,
    row {
        width = "fill",
        align_h = "end",
        children = {
            action_button("Idle & power settings", function()
                ui_state.toggle_modal("idle_settings")
            end, "battery-idle-settings", { tone = "text", height = theme.control.sm }),
        },
    },
}

return { kind = KIND, body = body }

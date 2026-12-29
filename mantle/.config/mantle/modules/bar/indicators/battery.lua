-- Drawn, so its fill is the real level; a bolt means charging, a plug that mains holds it. A desktop shows its first mouse or headset
-- instead, and nothing without one.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local battery_lib = require("lib.battery")
local cell = require("components.cell")
local glyph = require("components.glyph")
local button = require("modules.bar.button")
local tooltip = require("components.tooltip")
local ui_state = require("lib.ui_state")
local battery_panel = require("modules.bar.panels.battery_panel")

local SLOT = "battery"
local open = ui_state.panel_toggler(battery_panel.kind)

local present = mantle.battery:map(function(battery) return battery.present end, false)
local plugged = mantle.battery:map(function(battery)
    return battery.present and not battery_lib.is_draining(battery.state)
end, false)
local charging = mantle.battery:map(function(battery) return battery.present and battery.state == "charging" end, false)

-- Coloured only while draining low, since a normal charge is nothing to look at.
local ink = mantle.battery:map(function(battery)
    return battery_lib.at_most(battery, battery_lib.thresholds.low) and battery_lib.tint(battery.percent) or theme.FG
end, theme.FG)

-- `pulse` marks a change and `computed` keeps only the rising edge, so unplugging does not flash.
local plug_flash = computed({ pulse(plugged, theme.animation_fast_ms * 4), plugged }, function(fired, on)
    return fired and on
end)

-- A drawing, so in plain pixels.
local WIDTH, HEIGHT, LINE = 17, 12, 1.5
local INSIDE = WIDTH - 5
local BOLT = {
    { op = "M", points = { 4.6, 0 } }, { op = "L", points = { 0, 6.8 } }, { op = "L", points = { 2.7, 6.8 } },
    { op = "L", points = { 2, 12 } }, { op = "L", points = { 6.8, 5 } }, { op = "L", points = { 4, 5 } }, { op = "Z", points = {} },
}
local PLUG = {
    { op = "M", points = { 1.2, 0.5 } }, { op = "L", points = { 2.5, 0.5 } }, { op = "L", points = { 2.5, 3.5 } },
    { op = "L", points = { 4.5, 3.5 } }, { op = "L", points = { 4.5, 0.5 } }, { op = "L", points = { 5.8, 0.5 } },
    { op = "L", points = { 5.8, 3.5 } }, { op = "L", points = { 7, 3.5 } }, { op = "L", points = { 7, 6.5 } },
    { op = "L", points = { 4.4, 9 } }, { op = "L", points = { 4.4, 11.5 } }, { op = "L", points = { 2.6, 11.5 } },
    { op = "L", points = { 2.6, 9 } }, { op = "L", points = { 0, 6.5 } }, { op = "L", points = { 0, 3.5 } },
    { op = "L", points = { 1.2, 3.5 } }, { op = "Z", points = {} },
}

local picture = row {
    align_v = "center",
    visible = present,
    opacity = 1,
    animate = plug_flash:map(function(flashing)
        return {
            opacity = flashing and {
                duration = theme.animation_fast_ms,
                loops = 2,
                keyframes = { 1, 0, { value = 1, duration = 0 }, 1 },
            } or nil
        }
    end),
    children = {
        rect {
            width = WIDTH,
            height = HEIGHT,
            align_v = "center",
            radius = 3,
            border_width = LINE,
            border_color = ink,
            padding = 2.5,
            children = { rect {
                width = mantle.battery:map(function(battery) return INSIDE * battery.percent / 100 end, 0),
                height = "fill",
                radius = 1.3,
                background = ink,
            } },
        },
        rect {
            width = LINE, height = 4, radius = LINE / 2, margin = { left = 1 }, align_v = "center", background = ink,
            visible = util.choose(plugged, false, true),
        },
        path {
            width = 7, height = 12, margin = { left = 2 }, align_v = "center", commands = util.choose(charging, BOLT, PLUG), fill = ink, visible = plugged,
        },
    },
}

local PHRASES = {
    charging = "charging",
    discharging = "on battery",
    empty = "empty",
    fully_charged = "fully charged",
    pending_charge = "not charging",
    pending_discharge = "waiting to discharge",
}

return {
    indicator = button.new {
        slot = SLOT,
        name = "Battery",
        content = {
            picture,
            glyph(mantle.battery:map(function(battery)
                local device = battery.peripherals[1]
                return device and icons.device[device.kind] or icons.device.generic
            end, ""), theme.FG, theme.icon.md, { align_v = "center", visible = util.choose(present, false, true) }),
            cell(mantle.battery:map(function(battery) return battery.percent .. "%" end, ""), ink, theme.font.sm,
                { align_v = "center", visible = present }),
        },
        on = { left = open, right = open },
        open = ui_state.panel_showing(battery_panel.kind),
        visible = mantle.battery:map(function(battery) return battery.present or #battery.peripherals > 0 end, false),
    },
    tooltips = { tooltip {
        slot = SLOT,
        panel = battery_panel.kind,
        text = computed({ mantle.battery, battery_panel.charge_end }, function(battery, limit)
            if not battery.present then
                return table.concat(util.map(battery.peripherals, function(device)
                    return device.name .. ", " .. battery_panel.charge_of(device)
                end), "\n")
            end
            local eta = battery_lib.eta(battery, limit)
            return battery.percent .. "%, " .. (eta ~= "" and eta or PHRASES[battery.state] or "state unknown")
        end, "Battery"),
        detail = mantle.power:map(function(power)
            return power.on_battery == nil and "" or power.on_battery and "On battery" or "Plugged in"
        end, ""),
    } },
}

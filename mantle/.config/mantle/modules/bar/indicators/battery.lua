-- A battery filled to its level with the percent in it; a bolt means charging, a plug that mains holds it. Nearly
-- empty it is red all over, since a sliver and a red number on grey are its faintest look. A desktop shows
-- its first mouse or headset instead, and nothing without one.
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

-- Green while it charges, as the phone's; else coloured only while it drains low.
local ink = mantle.battery:map(function(battery)
    return battery.state == "charging" and theme.GREEN
        or battery_lib.at_most(battery, battery_lib.thresholds.low) and battery_lib.tint(battery.percent) or theme.FG
end, theme.FG)

local critical = mantle.battery:map(function(battery)
    return battery_lib.at_most(battery, battery_lib.thresholds.critical)
end, false)

-- `pulse` marks a change and `computed` keeps only the rising edge, so unplugging does not flash.
local plug_flash = computed({ pulse(plugged, theme.animation_fast_ms * 4), plugged }, function(fired, on)
    return fired and on
end)

-- A drawing, so in plain pixels, its heights odd or even as the bar's. One width for every level, so nothing beside it moves.
local ODD = theme.bar_height % 2
local EMPTY = theme.with_opacity(theme.FG, 0.26)
local WIDTH, HEIGHT = 36, 16 + ODD
local BOLT = {
    { op = "M", points = { 4.2, 0 } }, { op = "L", points = { 0, 6.2 } }, { op = "L", points = { 2.5, 6.2 } },
    { op = "L", points = { 1.8, 11 } }, { op = "L", points = { 6.2, 4.6 } }, { op = "L", points = { 3.6, 4.6 } }, { op = "Z", points = {} },
}
local PLUG = {
    { op = "M", points = { 1, 0 } }, { op = "L", points = { 2, 0 } }, { op = "L", points = { 2, 3 } },
    { op = "L", points = { 4, 3 } }, { op = "L", points = { 4, 0 } }, { op = "L", points = { 5, 0 } },
    { op = "L", points = { 5, 3 } }, { op = "L", points = { 6, 3 } }, { op = "L", points = { 6, 6 } },
    { op = "L", points = { 4, 8 } }, { op = "L", points = { 4, 11 } }, { op = "L", points = { 2, 11 } },
    { op = "L", points = { 2, 8 } }, { op = "L", points = { 0, 6 } }, { op = "L", points = { 0, 3 } },
    { op = "L", points = { 1, 3 } }, { op = "Z", points = {} },
}

local showing = ui_state.panel_showing(battery_panel.kind)
-- The open plate is too light for words on a light ground.
local empty = util.choose(showing, theme.with_opacity(theme.BG, 0.26), EMPTY)

local percent = mantle.battery:map(function(battery) return battery.percent end, 0)
-- Three figures fill it.
local marked = computed({ plugged, percent }, function(on, level) return on and level < 100 end)
-- Where the level ends: on a whole pixel, and beside a figure it would cut. Figures of this weight are 0.64 of their size wide, a 1 less.
local MARK, GAP = 6, 3
local function width_of(figure) return (figure == "1" and 0.42 or 0.64) * theme.font.xs end
local level_end = computed({ percent, marked, critical }, function(level, mark, low)
    if low then return WIDTH end
    -- At least a sliver that reads as the battery's end, not a stray line.
    local at, wide = math.max(3, math.floor(WIDTH * level / 100 + 0.5)), mark and MARK + GAP or 0
    for figure in tostring(level):gmatch(".") do wide = wide + width_of(figure) end
    local from = (WIDTH - wide) / 2
    for piece in ((mark and "+" or "") .. level):gmatch(".") do
        local to = from + (piece == "+" and MARK or width_of(piece))
        if at > from and at < to then return math.floor(at - from < to - at and from or to) end
        from = to + (piece == "+" and GAP or 0)
    end
    return at
end, 0)
local function words(color)
    return rect {
        width = WIDTH,
        height = HEIGHT,
        children = { row {
            align_h = "center",
            align_v = "center",
            spacing = GAP,
            children = {
                path { width = MARK, height = 12 - ODD, align_v = "center", fill = color, visible = marked,
                    commands = util.choose(charging, BOLT, PLUG) },
                cell(percent:map(tostring), color, theme.font.xs, { bold = true, align_v = "center" }),
            },
        } },
    }
end

local picture = row {
    align_v = "center",
    visible = present,
    spacing = 1,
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
            radius = 5,
            clip = "rounded",
            background = empty,
            children = {
                words(ink),
                -- The same words in dark, cut where the level ends.
                rect {
                    width = level_end,
                    height = "fill",
                    clip = "box",
                    background = ink,
                    children = { words(theme.BG) },
                },
            },
        },
        rect {
            width = 2,
            height = 4 + ODD,
            radius = 1,
            align_v = "center",
            background = computed({ level_end, ink, empty }, function(at, color, rest)
                if at == WIDTH then return color end
                return rest
            end, EMPTY),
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
        },
        on = { left = open, right = open },
        open = showing,
        visible = mantle.battery:map(function(battery) return battery.present or #battery.peripherals > 0 end, false),
    },
    tooltips = { tooltip {
        slot = SLOT,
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

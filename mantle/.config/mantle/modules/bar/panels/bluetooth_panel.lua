-- A connected audio device's codecs are its `mantle.audio` card's profiles, joined by MAC.
-- Discovery runs while the panel shows (`lib/ui_state.lua`).
local section_list = require("components.section_list")
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local audio_lib = require("lib.audio")
local action_button = require("components.action_button")
local toggle = require("components.toggle")
local section_header = require("components.section_header")
local panel_header = require("components.panel_header")
local panel_row = require("components.panel_row")
local panel_action_icon = require("components.panel_action_icon")
local panel_empty_state = require("components.panel_empty_state")
local connection_card = require("components.connection_card")
local segmented = require("components.segmented")
local spinner = require("components.spinner")
local disclosure = require("lib.disclosure")
local ui_state = require("lib.ui_state")

local KIND = "bluetooth"

ui_state.panel_showing(KIND):on_change(function(showing)
    if showing then
        mantle.bluetooth:start_discovery()
    else
        mantle.bluetooth:stop_discovery()
    end
end)

local function enabled(bluetooth)
    return bluetooth.enabled
end

local function device_icon(device)
    return icons.device[device.category or "generic"] or icons.device.generic
end

-- BlueZ names a device it has no name for by its address, and beacons advertise bare hex.
local function unnamed(device)
    local name = device.name or ""
    local digits = name:gsub("[%-:]", "")
    return #digits >= 12 and digits:match("^%x+$") ~= nil or name == ""
end

local function display_name(device)
    return (device.name or "") ~= "" and device.name or device.mac or "?"
end

local leading = connection_card.leading

local discoverable = mantle.bluetooth:map(function(bluetooth) return bluetooth.discoverable end, false)

local function state_line(bluetooth)
    if not bluetooth.available then
        return "Unavailable"
    end
    if not bluetooth.enabled then
        return "Off"
    end
    local connected = bluetooth.connected_devices or {}
    if #connected == 1 then
        return "Connected to " .. display_name(connected[1])
    end
    return #connected > 1 and string.format("%d connected", #connected) or "Not connected"
end

-- Bluetooth cards with a codec to pick, by MAC. Only these few fields, so PipeWire's volume and
-- stream pushes compare equal and leave the cards alone.
local codecs = mantle.audio:map(function(audio)
    local out = {}
    for _, card in ipairs((audio and audio.cards) or {}) do
        if card.mac ~= nil then
            local choices, labels, active = audio_lib.variant_choices(card)
            if #choices > 0 then
                out[card.mac] = { card = card.device, choices = choices, labels = labels, active = active }
            end
        end
    end
    return out
end, {})

-- ## Connected devices
-- A card each, keyed and built by MAC; everything that changes reads the live payload.
local open_mac = disclosure.state("bluetooth_open", "")

local connected = mantle.bluetooth:map(function(bluetooth)
    local out = {}
    if enabled(bluetooth) then
        for _, device in ipairs(util.sorted_devices(bluetooth.connected_devices)) do
            out[#out + 1] = { mac = device.mac, name = display_name(device), category = device.category }
        end
    end
    return out
end, {})

local function battery_color(level)
    return level <= util.battery_thresholds.critical and theme.RED
        or level <= util.battery_thresholds.low and theme.YELLOW or nil
end

local function device_card(item)
    local mac = item.mac
    local slot = "bluetooth-card-" .. mac
    local live = mantle.bluetooth:map(function(bluetooth)
        return util.find(bluetooth.connected_devices, function(device) return device.mac == mac end)
    end)
    local codec = codecs:map(function(all) return all[mac] end)
    local category = (item.category or "generic"):gsub("^%l", string.upper)
    return connection_card.card {
        slot = slot,
        leading = leading(device_icon(item), theme.ACCENT),
        title = item.name,
        subtitle = computed({ live, codec }, function(device, found)
            if device and device.busy then
                return device.busy .. "…"
            end
            local runs = { { text = "Connected" } }
            if device and device.battery then
                runs[#runs + 1] = { text = " · " }
                runs[#runs + 1] = { text = device.battery .. "% battery", color = battery_color(device.battery) }
            end
            if found then
                runs[#runs + 1] = { text = " · " .. found.active }
            end
            return runs
        end, "Connected"),
        connected = live:map(function(device) return device ~= nil and device.busy == nil end),
        expanded = open_mac:map(function(open) return open == mac end),
        toggle = function() open_mac:set(open_mac:get() == mac and "" or mac) end,
        -- Battery is in the subtitle already.
        details = {
            connection_card.facts({
                { "Type",    category == "Generic" and "Other" or category },
                { "Address", mac },
            }),
            column {
                width = "fill",
                spacing = theme.spacing.xs,
                visible = codec:map(function(found) return found ~= nil end),
                children = {
                    section_header("Codec"),
                    segmented {
                        slot = slot .. "-codec",
                        tone = "subtle",
                        options = codec:map(function(found) return found and found.labels or {} end),
                        value = codec:map(function(found) return found and found.active or "" end),
                        on_select = function(label)
                            local found = codec:get()
                            local choice = found and util.find(found.choices, function(candidate)
                                return candidate.label == label
                            end)
                            if choice and not choice.active then
                                mantle.audio:set_card_profile(found.card, choice.index)
                            end
                        end,
                    },
                },
            },
        },
        actions = {
            forget = function() mantle.bluetooth:forget(mac) end,
            disconnect = function() mantle.bluetooth:disconnect(mac) end,
        },
    }
end

-- ## Paired and available
-- A row keeps its key across connect and disconnect, so it changes in place rather than leaving
-- and arriving. Unnamed devices, mostly beacons and phones' random addresses, fold into one row.
local unnamed_open = disclosure.state("bluetooth_unnamed_open", false)

local rows = computed({ mantle.bluetooth, unnamed_open }, function(bluetooth, show_unnamed)
    local out = {}
    if not enabled(bluetooth) then
        return out
    end
    local function add(devices, paired)
        for _, device in ipairs(devices) do
            out[#out + 1] = { kind = "device", device = device, paired = paired, key = "device-" .. tostring(device.mac) }
        end
    end
    local paired = util.sorted_devices(bluetooth.paired_devices)
    if #paired > 0 then
        out[#out + 1] = { kind = "header", label = "paired", key = "header-paired" }
        add(paired, true)
    end
    local discovered = util.sorted_devices(bluetooth.discovered_devices)
    local named = util.filter(discovered, function(device) return not unnamed(device) end)
    local nameless = util.filter(discovered, unnamed)
    if #discovered > 0 or bluetooth.discovering then
        out[#out + 1] = { kind = "header", label = "available", key = "header-available" }
    end
    add(named)
    if #nameless > 0 then
        out[#out + 1] = { kind = "fold", count = #nameless, key = "fold" }
        if show_unnamed then
            add(nameless)
        end
    end
    return out
end, {})

local function device_row(item)
    if item.kind == "header" then
        return section_header(item.label, item.label == "available"
            and util.shown_when(mantle.bluetooth, function(bluetooth) return bluetooth.discovering end) or nil)
    end
    if item.kind == "fold" then
        return panel_row {
            slot = "bluetooth-unnamed",
            leading = leading(icons.device.generic, theme.DIM),
            title = string.format("%d unnamed device%s", item.count, item.count == 1 and "" or "s"),
            color = theme.DIM,
            expanded = unnamed_open,
        }
    end
    local device = item.device
    local slot = "bluetooth-device-" .. tostring(device.mac)
    if device.busy ~= nil then
        -- No click, so a second pair or connect cannot start over the first.
        return panel_row {
            slot = slot,
            leading = leading(device_icon(device), theme.FG),
            title = display_name(device),
            subtitle = device.busy .. "…",
            trailing = spinner(true, theme.icon.md),
        }
    end
    -- A blocked row offers nothing BlueZ would refuse, and it binds no hover, so Forget stays shown.
    local trailing, on_activate, hint
    if item.paired then
        hint = "Click to connect"
        trailing = panel_action_icon(icons.trash, function()
            mantle.bluetooth:forget(device.mac)
        end, { slot = slot .. "-forget", tint = theme.RED, visible = device.blocked or hover(slot) })
        on_activate = function() mantle.bluetooth:connect(device.mac) end
    else
        hint = not unnamed(device) and "Click to pair" or nil
        on_activate = function() mantle.bluetooth:pair(device.mac) end
        trailing = not device.blocked and action_button("Pair", on_activate, slot .. "-pair",
            { tone = "subtle", height = theme.control.sm, visible = hover(slot) }) or nil
    end
    return panel_row {
        slot = slot,
        leading = leading(device_icon(device), theme.FG),
        title = display_name(device),
        subtitle = device.blocked and "Blocked" or hint,
        trailing = trailing,
        on_activate = not device.blocked and on_activate or nil,
    }
end

local body = {
    panel_header {
        title = "Bluetooth",
        icon = mantle.bluetooth:map(function(bluetooth)
            return enabled(bluetooth) and icons.bt_on or icons.bt_off
        end, icons.bt_off),
        active = mantle.bluetooth:map(enabled, false),
        subtitle = util.label(mantle.bluetooth, state_line),
        trailing = {
            -- No adapter means no switch to flip. Hidden rather than greyed, because `toggle` has
            -- no disabled look.
            rect {
                visible = mantle.bluetooth:map(function(bluetooth)
                    return bluetooth.available
                end, false),
                children = {
                    toggle(mantle.bluetooth, enabled, function(new_value)
                        mantle.bluetooth:set_enabled(new_value)
                    end, "bluetooth-power"),
                },
            },
        },
    },
    -- Lets devices find this one; the agent asks before any pairs.
    connection_card.frame(discoverable, {
        visible = mantle.bluetooth:map(enabled, false),
        children = {
            panel_row {
                leading = leading(util.choose(discoverable, icons.bt_visible, icons.bt_hidden),
                    util.choose(discoverable, theme.ACCENT, theme.DIM)),
                title = util.bold("Visible"),
                color = util.choose(discoverable, theme.ACCENT, theme.FG),
                subtitle = util.choose(discoverable, "Others can find this PC", "Hidden from other devices"),
                trailing = toggle(mantle.bluetooth, function(bluetooth)
                    return bluetooth.discoverable
                end, function(on)
                    mantle.bluetooth:set_discoverable(on)
                end, "bluetooth-visible"),
            },
        },
    }),
    list {
        width = "fill",
        spacing = theme.spacing.xs,
        visible = connected:map(function(items) return #items > 0 end),
        items = connected,
        each = device_card,
        key = function(item) return item.mac end,
    },
    section_list(rows, "bluetooth_devices", device_row),
    panel_empty_state(
        util.label(mantle.bluetooth, function(bluetooth)
            if not bluetooth.available then
                return "No Bluetooth adapter found"
            elseif not bluetooth.enabled then
                return "Turn on Bluetooth to see devices"
            end
            return "No devices found"
        end),
        computed({ mantle.bluetooth, rows, connected }, function(_, out, cards)
            return #out == 0 and #cards == 0
        end, false)
    ),
}

return { kind = KIND, body = body }

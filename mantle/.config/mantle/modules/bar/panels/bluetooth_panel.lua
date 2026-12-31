-- The connected device as the panel's hero, or a row each when there are several, then every other device in
-- one list. A connected audio device's codecs are its `mantle.audio` card's profiles, joined by MAC.
-- Discovery runs while the panel shows (`lib/ui_state.lua`).
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local battery_lib = require("lib.battery")
local audio_lib = require("lib.audio")
local bluetooth_lib = require("lib.bluetooth")
local actions = require("lib.actions")
local disclosure = require("lib.disclosure")
local ui_state = require("lib.ui_state")
local cell = require("components.cell")
local toggle = require("components.toggle")
local spinner = require("components.spinner")
local panel_header = require("components.panel_header")
local hero = require("components.hero")
local section_header = require("components.section_header")
local section_list = require("components.section_list")
local panel_row = require("components.panel_row")
local panel_action_icon = require("components.panel_action_icon")
local panel_empty_state = require("components.panel_empty_state")
local action_button = require("components.action_button")
local segmented = require("components.segmented")

local KIND = "bluetooth"
local LIST = "bluetooth_devices"

ui_state.panel_showing(KIND):on_change(function(showing)
    if showing then
        mantle.bluetooth:start_discovery()
    else
        mantle.bluetooth:stop_discovery()
    end
end)

local powered = mantle.bluetooth:map(function(bluetooth) return bluetooth.enabled end, false)
local discovering = mantle.bluetooth:map(function(bluetooth) return bluetooth.enabled and bluetooth.discovering end,
    false)

-- BlueZ ends it after `DiscoverableTimeout`. The clock it began at, 0 when it was already on.
local VISIBLE_SECONDS = 180
local visible = mantle.bluetooth:map(function(bluetooth) return bluetooth.discoverable end, false)
local visible_since = state("bluetooth_visible_since", 0)
mantle.bluetooth:on_change(function(bluetooth, previous)
    if previous and bluetooth.discoverable ~= previous.discoverable then
        visible_since:set(bluetooth.discoverable and mantle.clock:now() or 0)
    end
end)
local visible_words = computed({ visible, visible_since, mantle.clock }, function(on, since, system)
    local left = since + VISIBLE_SECONDS - system.monotonic
    return on and left > 0 and "Turns off in " .. util.clock(math.ceil(left)) or on and "Turns off by itself"
        or "For 3 minutes at a time"
end, "")

local function device_icon(device)
    return icons.device[device.category or "generic"] or icons.device.generic
end

-- BlueZ names a device it has no name for by its address, and beacons advertise bare hex.
local function unnamed(device)
    local digits = device.name:gsub("[%-:]", "")
    return #digits >= 12 and digits:match("^%x+$") ~= nil or device.name == ""
end

local function display_name(device)
    return device.name ~= "" and device.name or device.mac
end

-- Bluetooth cards with a codec to pick, by MAC. Only these few fields, so PipeWire's volume and
-- stream pushes compare equal and leave the panel alone.
local codecs = mantle.audio:map(function(audio)
    local out = {}
    for _, card in ipairs(audio.cards) do
        if card.mac ~= nil then
            out[card.mac] = audio_lib.variants(card)
        end
    end
    return out
end, {})

-- ## Connected devices
-- Keyed and built by MAC; what changes reads the live payload.
local open_mac = disclosure.state("bluetooth_open", "")

local connected = mantle.bluetooth:map(function(bluetooth)
    if not bluetooth.enabled then return {} end
    local devices = util.sorted_by_name(bluetooth.connected_devices, "mac")
    return util.map(devices, function(device)
        return { mac = device.mac, name = display_name(device), category = device.category, solo = #devices == 1 }
    end)
end, {})

-- The device whose last pairing or connection came to nothing. The engine only drops `busy`, so where the
-- device is left says how it went. Its row says so until it is tried again.
local failed_mac = disclosure.state("bluetooth_failed", "")

local function failed_device(bluetooth, previous)
    local function dropped(list, action)
        local trying = util.filter(previous[list], function(device) return device.busy == action end)
        return util.find(bluetooth[list], function(device)
            return not device.busy and util.find(trying, function(before) return before.mac == device.mac end) ~= nil
        end)
    end
    return dropped("discovered_devices", "pairing") or dropped("paired_devices", "connecting")
end

-- Counts the arrivals, so the hero lights up once for each.
local arrivals = state("bluetooth_arrivals", 0)
local arrived = pulse(arrivals, 1400)
mantle.bluetooth:on_change(function(bluetooth, previous)
    local function linked(state, mac)
        return util.find(state.connected_devices, function(device) return device.mac == mac end) ~= nil
    end
    if not linked(bluetooth, open_mac:get()) then open_mac:set("") end
    local failed = previous and bluetooth.enabled and failed_device(bluetooth, previous)
    if failed then
        failed_mac:set(failed.mac)
        -- The open panel says it in the device's row.
        if util.find(bluetooth.paired_devices, function(device) return device.mac == failed.mac end)
            and not ui_state.panel_is(KIND) then
            process.detach("notify-send", { "-a", "Bluetooth", "-i", "bluetooth", "--",
                "Couldn't connect " .. display_name(failed), "Check that it is on, nearby and not in use elsewhere." })
        end
    elseif linked(bluetooth, failed_mac:get()) then
        failed_mac:set("")
    end
    if previous and util.find(bluetooth.connected_devices, function(device) return not linked(previous, device.mac) end) then
        arrivals:set(arrivals:get() + 1)
    end
end)

local function live_device(mac)
    return mantle.bluetooth:map(function(bluetooth)
        return util.find(bluetooth.connected_devices, function(device) return device.mac == mac end)
    end)
end

local function status(device)
    if device and device.busy then
        return util.humanize(device.busy)
    end
    return device and device.battery
        and { { text = "Battery " .. device.battery .. "%", color = battery_lib.tint(device.battery) } } or "Connected"
end

local function disconnect_button(mac, live)
    return action_button("Disconnect", function() mantle.bluetooth:disconnect(mac) end, "bluetooth-disconnect-" .. mac,
        { disabled = live:map(function(device) return device == nil or device.busy ~= nil end) })
end

-- How many list rows an open fold takes, so the list can give up as many.
local fold_rows = computed({ open_mac, codecs }, function(mac, all)
    return mac == "" and 0 or all[mac] and 3 or 1
end)

local function device_details(mac, codec)
    local slot = "bluetooth-codec-" .. mac
    local has_codec = codec:map(function(found) return found ~= nil end)
    local label = section_header("Codec", { top = theme.spacing.xs })
    label.visible = has_codec
    return column {
        width = "fill",
        min_height = has_codec:map(function(has) return (has and 3 or 1) * theme.control.lg end),
        children = {
            label,
            segmented {
                slot = slot,
                options = codec:map(function(found) return found and found.labels or {} end),
                value = codec:map(function(found) return found and found.active or "" end),
                on_select = function(name)
                    local found = codec:get()
                    local choice = found and util.find(found.choices, function(candidate)
                        return candidate.label == name
                    end)
                    if choice and not choice.active then
                        mantle.audio:set_card_profile(found.card, choice.index)
                    end
                end,
                visible = has_codec,
            },
            row {
                width = "fill",
                margin = has_codec:map(function(has) return { top = has and theme.spacing.sm or theme.spacing.xs } end),
                spacing = theme.spacing.sm,
                align_v = "center",
                children = {
                    cell(mac, theme.DIM, theme.font.xs, { width = "fill", align_v = "center", font = theme.mono_font }),
                    action_button("Forget", function() mantle.bluetooth:forget(mac) end, "bluetooth-forget-" .. mac,
                        { confirm = "Forget?" }),
                },
            },
        },
    }
end

local function connected_device(item)
    local mac = item.mac
    local live = live_device(mac)
    local codec = codecs:map(function(all) return all[mac] end)
    local codec_name = codec:map(function(found) return found and found.active or "" end)
    local expanded = util.is(open_mac, mac)
    local function fold(props)
        props.slot = "bluetooth-connected-" .. mac
        props.expanded = expanded
        props.on_activate = function() open_mac:set(expanded:get() and "" or mac) end
        props.details = device_details(mac, codec)
        return panel_row(props)
    end
    if not item.solo then
        return fold {
            icon = device_icon(item),
            title = util.bold(util.name(item.name)),
            subtitle = live:map(status),
            trailing = disconnect_button(mac, live),
        }
    end
    return column {
        width = "fill",
        children = {
            hero {
                fit = "bluetooth-" .. mac,
                icon = device_icon(item),
                title = item.name,
                detail = live:map(status),
                action = disconnect_button(mac, live),
                glow = arrived,
                bottom = 0,
            },
            fold { title = "Details", value = codec_name },
        },
    }
end

-- ## Every other device
-- Paired first. Unnamed devices, mostly beacons and phones' random addresses, fold into one row.
local unnamed_open = disclosure.state("bluetooth_unnamed_open", false)

local rows = computed({ mantle.bluetooth, unnamed_open, failed_mac }, function(bluetooth, show_unnamed, failed)
    if not bluetooth.enabled then return {} end
    local function device_rows(devices, paired)
        return util.map(devices, function(device)
            return { device = device, paired = paired, failed = device.mac == failed, key = "device-" .. device.mac }
        end)
    end
    local discovered = util.sorted_by_name(bluetooth.discovered_devices, "mac")
    local nameless = util.filter(discovered, unnamed)
    local out = util.concat(device_rows(util.sorted_by_name(bluetooth.paired_devices, "mac"), true),
        device_rows(util.filter(discovered, function(device) return not unnamed(device) end)))
    if #nameless > 0 then
        out[#out + 1] = { count = #nameless, key = "unnamed" }
        if show_unnamed then
            out = util.concat(out, device_rows(nameless))
        end
    end
    return out
end, {})

local function device_row(item)
    if item.count then
        return panel_row {
            slot = "bluetooth-unnamed",
            icon = icons.device.generic,
            title = unnamed_open:map(function(open)
                return string.format("%s %d unnamed device%s", open and "Hide" or "Show", item.count,
                    item.count == 1 and "" or "s")
            end),
            expanded = unnamed_open,
        }
    end
    local device, mac = item.device, item.device.mac
    local slot = "bluetooth-device-" .. mac
    local nameless = not item.paired and unnamed(device)
    local function try(action)
        return function()
            failed_mac:set("")
            mantle.bluetooth[action](mantle.bluetooth, mac)
        end
    end
    local pair = try("pair")
    local function forget(visible)
        return action_button(nil, function() mantle.bluetooth:forget(mac) end, slot .. "-forget",
            { size = "small", tone = "text", glyph = icons.trash, confirm = "Forget?", visible = visible })
    end
    local props = {
        slot = slot,
        icon = device_icon(device),
        title = nameless and "Unknown, " .. mac or display_name(device),
        title_size = nameless and theme.font.xs or nil,
        color = nameless and theme.DIM or nil,
    }
    -- A busy or blocked row takes no click, so nothing starts twice and nothing is offered that BlueZ refuses.
    if device.busy then
        props.value = util.humanize(device.busy)
        -- Disconnecting ends a connect that has no answer yet; BlueZ alone ends a pairing.
        props.trailing = device.busy == "connecting"
            and action_button("Cancel", function() mantle.bluetooth:disconnect(mac) end, slot .. "-cancel")
            or spinner(true, theme.icon.md)
    elseif device.blocked then
        props.value = "Blocked"
        props.trailing = item.paired and forget() or nil
    elseif item.paired then
        props.value, props.hint = "Paired", "Connect"
        props.aside = forget()
        props.on_activate = try("connect")
    else
        props.trailing = action_button("Pair", pair, slot .. "-pair", { size = "small" })
        props.on_activate = pair
    end
    -- True of a cancelled or refused one too, which the engine tells apart from a failure only in its log.
    if item.failed and not device.busy then
        props.value, props.value_color = item.paired and "Didn't connect" or "Didn't pair", theme.RED
    end
    return panel_row(props)
end

-- The list gives up what stands above it, so the panel keeps its height and the next row still peeks.
local list_height = computed({ connected, fold_rows }, function(devices, taken)
    local above = #devices == 0 and -1 or #devices == 1 and 0 or #devices
    return math.max(theme.control.lg, theme.panel_list_height - theme.list_peek - (above + taken) * theme.control.lg)
        + theme.list_peek
end, theme.panel_list_height)

-- What unfolds is the end of the list, so its row goes up to make room.
local offset = disclosure.scroll(LIST)
unnamed_open:on_change(function(open)
    for index, item in ipairs(open and rows:get() or {}) do
        if item.count then offset:scroll_to((index - 1) * theme.control.lg) end
    end
end)

-- Something other than the unnamed fold to pick.
local named = rows:map(function(out) return out[1] ~= nil and out[1].count == nil end)
local listed = rows:map(function(out) return #out > 0 end)
local nearby = computed({ rows, named, discovering }, function(out, choice, looking)
    local busy = util.find(out, function(item) return item.device ~= nil and item.device.busy ~= nil end)
    if busy and busy.device.busy ~= "disconnecting" then
        return (busy.device.busy == "pairing" and "Pairing with " or "Connecting to ")
            .. util.name(display_name(busy.device)) .. "…"
    end
    return choice and "Pick a device below" or looking and "Looking for devices"
        or #out > 0 and "No named devices nearby" or "No devices nearby"
end, "")

local body = {
    panel_header {
        title = "Bluetooth",
        bottom = theme.spacing.lg,
        trailing = {
            panel_action_icon(icons.refresh, function() mantle.bluetooth:start_discovery() end,
                { slot = "bluetooth-scan", spinning = discovering, visible = powered }),
            -- No adapter means no switch to flip.
            toggle(powered, bluetooth_lib.set_enabled, "bluetooth-power", {
                visible = mantle.bluetooth:map(function(bluetooth) return bluetooth.available end, false),
            }),
        },
    },
    column {
        width = "fill",
        visible = powered,
        children = connected:map(function(devices)
            if #devices == 1 then return {} end
            return { hero {
                icon = #devices > 0 and icons.bt_conn or icons.bt_on,
                title = #devices > 0 and #devices .. " connected" or "Not connected",
                -- The rows below name them.
                detail = #devices == 0 and nearby or nil,
                glow = arrived,
                -- With the label's own room, as far as the rows of a connected one stand.
                bottom = #devices == 0 and theme.spacing.lg or nil,
            } }
        end),
    },
    list {
        width = "fill",
        items = connected,
        each = connected_device,
        key = function(item) return item.mac .. (item.solo and "-solo" or "") end,
    },
    column {
        width = "fill",
        visible = powered,
        children = {
            column {
                width = "fill",
                visible = listed,
                children = {
                    section_header("Devices", { top = theme.spacing.sm }),
                    section_list(rows, LIST, device_row, { max_height = list_height }),
                },
            },
            -- Lets devices find this one; the agent asks before any pairs.
            panel_row {
                icon = icons.bt_visible,
                title = "Visible to others",
                subtitle = visible_words,
                top = theme.spacing.xs,
                foot = true,
                trailing = toggle(visible, function(on) mantle.bluetooth:set_discoverable(on) end, "bluetooth-visible"),
            },
        },
    },
    panel_empty_state(
        mantle.bluetooth:map(function(bluetooth)
            return bluetooth.available and "Turn on to see devices" or "No Bluetooth adapter found"
        end, "No Bluetooth adapter found"),
        util.choose(powered, false, true),
        { icon = icons.bt_off }
    ),
}

actions.add {
    id = "bluetooth",
    name = "Bluetooth",
    icon = icons.bt_on,
    group = "Switches",
    at = 2,
    kind = "panel",
    words = "pair, wireless headphones, earbuds",
    visible = mantle.bluetooth:map(function(bluetooth) return bluetooth.available end, false),
    on = powered,
    toggle = function() bluetooth_lib.set_enabled(not powered:get()) end,
    run = function() ui_state.open_from_bar(KIND) end,
}

return { kind = KIND, spacing = 0, body = body }

-- The link in use as the panel's hero, its details in a fold, then the networks in reach. A password is asked
-- under the row it is for, a hidden network in the fold at the end.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local actions = require("lib.actions")
local airplane = require("lib.airplane")
local network_lib = require("lib.network")
local network_dns = require("lib.network_dns")
local disclosure = require("lib.disclosure")
local join = require("lib.network_join")
local ui = require("lib.ui_state")
local cell = require("components.cell")
local glyph = require("components.glyph")
local toggle = require("components.toggle")
local panel_header = require("components.panel_header")
local hero = require("components.hero")
local section_header = require("components.section_header")
local section_list = require("components.section_list")
local panel_row = require("components.panel_row")
local panel_action_icon = require("components.panel_action_icon")
local panel_empty_state = require("components.panel_empty_state")
local action_button = require("components.action_button")
local callout = require("components.callout")
local reveal = require("components.reveal")
local segmented = require("components.segmented")
local details = require("modules.bar.panels.network.details")
local hidden = require("modules.bar.panels.network.hidden")
local password = require("modules.bar.panels.network.password")

local KIND = "network"
local LIST = "network_aps"

-- The device the list and actions target: the pick while it exists, else the primary (first).
-- `nil` without Wi-Fi hardware.
local picked = state("network_device", "")
local device = computed({ mantle.network, picked }, function(network, id)
    local devices = network.wifi_devices
    return util.find(devices, function(candidate)
        return candidate.id == id
    end) or devices[1]
end)
local joined = device:map(network_lib.active_access_point)
local wired = mantle.network:map(function(network) return network.networking_enabled and network.ethernet_enabled end,
    false)
local wifi_on = mantle.network:map(function(network)
    return network.networking_enabled and network.wifi_present and network.wifi_enabled
end, false)
-- The Wi-Fi link takes the hero, or a row of its own under a wired one.
local wifi_leads = computed({ wired, joined }, function(cable, ap) return not cable and ap ~= nil end, false)
local wifi_follows = computed({ wired, joined }, function(cable, ap) return cable and ap ~= nil end, false)

-- NetworkManager reports Mb/s, `nil` when unknown.
local function speed_text(mbps)
    return mbps and (mbps >= 1000 and string.format("%g Gbit/s", mbps / 1000) or string.format("%d Mbit/s", mbps))
        or "Connected"
end

local function fan(ap)
    return icons.wifi[network_lib.signal_tier(ap.strength)]
end

-- ## Joins
-- Counts the joins that worked, so the hero lights up once for each.
local arrivals = state("network_arrivals", 0)
local arrived = pulse(arrivals, 1400)

mantle.network:on_change(function(network, previous)
    if previous == nil then
        return
    end
    local error = network.connect_error
    if error and previous.connect_error == nil and not ui.panel_is(KIND) then
        process.detach("notify-send", { "-a", "Wi-Fi", "-i", "network-wireless", "--",
            "Couldn't join " .. error.ssid, util.sentence(error.message) })
    end
    if previous.connecting_ssid ~= nil and network.connecting_ssid == nil and network.connect_error == nil then
        -- An aborted join also clears `connecting_ssid` with no error, so success is the joining radio
        -- now holding that network, not the spinner stopping.
        local radio = util.find(previous.wifi_devices, function(candidate) return candidate.connecting_ssid ~= nil end)
        local now = network_lib.active_access_point(radio and util.find(network.wifi_devices, function(candidate)
            return candidate.id == radio.id
        end))
        if now ~= nil and now.ssid == previous.connecting_ssid then
            join.clear()
            arrivals:set(arrivals:get() + 1)
        end
    end
end)

-- Saved first. Within each, by tier, not raw strength, so scan jitter cannot swap rows under the pointer.
local function before(left, right)
    if left.ap.saved ~= right.ap.saved then
        return left.ap.saved
    elseif left.tier ~= right.tier then
        return left.tier > right.tier
    end
    return left.sort_name < right.sort_name
end

local rows = computed({ mantle.network, device, join.asked }, function(network, target, asked)
    local connecting = network.connecting_ssid
    local joining = target and network_lib.wifi_joining(target)
    -- The joined network is above the list. A hidden one is scanned under an empty name. One whose password is being
    -- tried counts as active too, and stays: the field sits under its row.
    local out = util.map(util.filter(target and target.available_networks, function(ap)
        return (not ap.active or ap.ssid == asked) and ap.ssid ~= ""
    end), function(ap)
        return {
            ap = ap,
            key = "ap-" .. ap.ssid,
            tier = network_lib.signal_tier(ap.strength),
            sort_name = ap.ssid:lower(),
            connecting = joining == ap.ssid,
            blocked = connecting ~= nil and connecting ~= ap.ssid,
        }
    end)
    table.sort(out, before)
    return out
end, {})

-- The row whose password is asked. A network that is not in the list, or was typed, is asked for in the hidden fold.
local asked_row = computed({ join.asked, join.hidden_ssid, rows }, function(ssid, typed, listed)
    return ssid ~= "" and ssid ~= typed and util.find(listed, function(entry) return entry.ap.ssid == ssid end) and ssid or
        ""
end)
local asked_in_fold = computed({ join.asked, asked_row },
    function(ssid, row_ssid) return ssid ~= "" and row_ssid == "" end)
asked_in_fold:on_change(function(asking)
    if asking and join.hidden_ssid:get() == "" then
        join.hidden_ssid:set(join.asked:get())
        join.hidden_draft:set(join.asked:get())
        join.hidden_open:set(true)
    end
end)

local function access_point_row(entry)
    local ap = entry.ap
    local ssid = ap.ssid
    local slot = "network-ap-" .. ssid
    local asking = util.is(asked_row, ssid)
    local open = not ap.secure
    local trailing
    if entry.connecting then
        -- The field's own button cancels.
        trailing = action_button("Cancel", join.cancel, slot .. "-cancel", { visible = util.choose(asking, false, true) })
    elseif not ap.saved and not open then
        trailing = glyph(icons.lock, theme.DIM, theme.icon.sm)
    end
    local line = panel_row {
        slot = slot,
        icon = fan(ap),
        title = ssid,
        -- Only the faster bands are news; 2.4 GHz is the baseline every router has.
        note = hover(slot):map(function(hot) return hot and ap.band ~= "2.4 GHz" and ap.band or "" end),
        value = entry.connecting and "Connecting" or ap.saved and "Saved" or open and "Open" or nil,
        value_color = not entry.connecting and not ap.saved and open and theme.PEACH or nil,
        hint = not entry.connecting and (ap.saved or open) and "Connect" or nil,
        opacity = entry.blocked and theme.opacity.disabled or nil,
        aside = ap.saved and not entry.connecting and action_button(nil, function()
            mantle.network:forget(ssid)
        end, "network-forget-" .. ssid, { size = "small", tone = "text", glyph = icons.trash, confirm = "Forget?" }) or nil,
        trailing = trailing,
        on_activate = not entry.blocked and function()
            -- A second connect would stop the join and start over.
            if entry.connecting then
                return
            elseif asking:get() then
                join.clear()
                return
            end
            join.clear()
            -- `hidden` is required; scanned `available_networks` entries are not hidden.
            mantle.network:connect_device(ssid, false, device:get().id)
        end or nil,
    }
    return column {
        width = "fill",
        children = asking:map(function(here) return here and { line, password.node } or { line } end),
    }
end

-- ## Details
local wifi_open = disclosure.state("network_details_open", false)
local wired_open = disclosure.state("network_wired_open", false)
local wifi_rows, wired_rows = details.rows("wifi", wifi_open), details.rows("ethernet", wired_open)

local wifi_details = details.fold("wifi", {
    profile = computed({ mantle.network_profiles, joined }, function(state, ap)
        return ap and network_dns.active_profile(state, "wifi", ap.ssid)
    end),
    dns = device:map(function(target) return target and target.dns or {} end),
    facts = joined:map(function(ap)
        return ap and string.format("%s, signal %d%%", ap.secure and "secured" or "open to anyone", ap.strength) or ""
    end),
    forget = function()
        local ap = joined:get()
        if ap then
            mantle.network:forget(ap.ssid)
        end
    end,
}, wifi_rows)
local wired_details = details.fold("ethernet", {
    profile = mantle.network_profiles:map(function(state)
        return network_dns.active_profile(state, "ethernet")
    end),
    dns = mantle.network:map(function(network) return network.ethernet_dns end),
}, wired_rows)

local function disconnect_wifi()
    mantle.network:disconnect_wifi_device(device:get().id)
end

local ip = device:map(function(target) return target and target.wifi_ip or "" end)

-- One node, under the hero or under its own row on a wired link, so both rows measure it by one name.
local WIFI_FOLD = "network-wifi-details"
local function details_row(expanded, fold, value, slot)
    return panel_row { slot = slot, title = "Details", value = value, expanded = expanded, details = fold }
end

-- An association still getting an address is joined but not yet connected.
local function settling(ap, target)
    return ap ~= nil and network_lib.wifi_joining(target) == ap.ssid
end

local wired_hero = {
    hero {
        icon = icons.ethernet,
        title = "Ethernet",
        detail = mantle.network:map(function(network)
            return network_lib.no_internet(network) and "No internet" or speed_text(network.ethernet_speed)
        end),
        action = action_button("Disconnect", function() mantle.network:set_ethernet_enabled(false) end, "network-wired-disconnect"),
        bottom = 0,
    },
    details_row(wired_open, wired_details, mantle.network:map(function(network) return network.ethernet_ip or "" end),
        "network-wired-details"),
    section_header("Wi-Fi networks", {
        top = theme.spacing.sm,
        trailing = toggle(wifi_on, function(on) mantle.network:set_wifi_enabled(on) end, "network-wifi-power"),
    }),
    cell("Turn on to see networks", theme.DIM, theme.font.sm, { visible = util.choose(wifi_on, false, true) }),
}
wired_hero[3].visible = mantle.network:map(function(network) return network.wifi_present end, false)
wired_hero[4].visible = mantle.network:map(
    function(network) return network.wifi_present and not network.wifi_enabled end, false)

local wifi_row = panel_row {
    slot = WIFI_FOLD,
    icon = joined:map(function(ap) return ap and fan(ap) or icons.wifi_none end),
    title = joined:map(function(ap) return ap and ap.ssid or "" end),
    value = computed({ joined, device }, function(ap, target)
        return settling(ap, target) and "Getting an address" or target and target.wifi_ip or "Connected"
    end),
    trailing = action_button("Disconnect", disconnect_wifi, "network-wifi-row-disconnect"),
    expanded = wifi_open,
    details = wifi_details,
}

local wifi_hero = {
    hero {
        fit = "network-wifi",
        icon = joined:map(function(ap) return ap and fan(ap) or icons.wifi_none end),
        title = joined:map(function(ap) return ap and ap.ssid or "" end),
        detail = computed({ joined, device, mantle.network }, function(ap, target, network)
            return settling(ap, target) and "Getting an address" or ap and network_lib.link_text(ap, network) or ""
        end),
        action = action_button("Disconnect", disconnect_wifi, "network-disconnect"),
        glow = arrived,
        bottom = 0,
    },
    details_row(wifi_open, wifi_details, ip, WIFI_FOLD),
    section_header("Networks", { top = theme.spacing.sm }),
}

local scanning = device:map(function(target) return target ~= nil and target.scanning == true end)
local any = rows:map(function(listed) return #listed > 0 end)

local no_hero = {
    hero {
        icon = icons.wifi_none,
        title = "Not connected",
        detail = computed({ device, any, scanning }, function(target, choice, looking)
            return network_lib.joining_text({ target }) or choice and "Pick a network below"
                or looking and "Looking for networks" or "No networks found"
        end),
        bottom = 0,
    },
    section_header("Networks", { top = theme.spacing.xl }),
}
no_hero[2].visible = any

-- ## Panel
-- Picked by `children`, not `visible`: one Wi-Fi fold serves two of them.
local top = column {
    width = "fill",
    children = computed({ wired, wifi_leads, wifi_follows, wifi_on }, function(cable, leads, follows, radio)
        if cable then
            return follows and util.concat(wired_hero, { wifi_row }) or wired_hero
        end
        return leads and wifi_hero or radio and no_hero or {}
    end, {}),
}

-- The hidden network's fold: its name, then buttons or a password, with half a row more to say what is wrong.
local hidden_height = computed({ asked_in_fold, join.failed_once }, function(asking, failed)
    return theme.control.lg * 2 + theme.spacing.sm + (asking and failed and theme.control.lg // 2 or 0)
end)

-- A join failed, until NetworkManager gets onto that network by itself. A password field says its own.
local failed = computed({ mantle.network, join.asked }, function(network, asked)
    local error = network.connect_error
    return asked == "" and error ~= nil and network.connecting_ssid == nil
        and util.find(network.wifi_devices, function(target)
            local ap = network_lib.active_access_point(target)
            return ap ~= nil and ap.ssid == error.ssid and not network_lib.wifi_joining(target)
        end) == nil
end, false)

-- Two lines in their callout, clear of the switch above and of the ground a row paints below.
local ERROR_HEIGHT = 2 * (theme.line_height(theme.font.sm) + theme.spacing.sm) + theme.spacing.xs + theme.spacing.sm

-- The list gives up what an open fold or the error takes, so the panel keeps its height and the next row still peeks.
local list_height = computed({ wired, joined, wifi_rows, wired_rows, join.hidden_open, hidden_height, failed },
    function(cable, ap, wifi_taken, wired_taken, typing, typed_height, error_shown)
        local taken = (cable and wired_taken or 0) + (ap and wifi_taken or 0)
        -- Without a link there is no Details row, and a Wi-Fi link under a wired one adds its own.
        taken = taken + (cable and ap and 1 or not cable and not ap and -1 or 0)
        return math.max(theme.control.lg + theme.list_peek, theme.panel_list_height - taken * theme.control.lg
            - (typing and typed_height or 0) - (error_shown and ERROR_HEIGHT or 0))
    end, theme.panel_list_height)

local offset, view = disclosure.scroll(LIST), geometry(LIST .. "-view")
asked_row:on_change(function(ssid)
    for index, entry in ipairs(rows:get()) do
        if ssid ~= "" and entry.ap.ssid == ssid then
            -- The field's bottom, clear of the fade.
            local bottom = (index + 1) * theme.control.lg + theme.spacing.xl
            offset:scroll_to(math.max(offset:get(), bottom - view:get().height))
        end
    end
end)

-- An open scans now and every 10 s after; a close cancels. Cancelling first keeps a quick close and
-- reopen from running two.
---@type TimerHandle?
local rescan = nil

local function scan()
    local target = device:get()
    if target and wifi_on:get() then
        mantle.network:scan_device(target.id)
    end
end

ui.panel_showing(KIND):on_change(function(showing)
    if rescan ~= nil then
        rescan:cancel()
        rescan = nil
    end
    if showing then
        rescan = interval(10000, scan)
        scan()
    else
        join.clear()
    end
end)

-- The pill is the Wi-Fi radio's, or all networking's on a wired link or without a radio.
local power = computed({ mantle.network, wired, wifi_on }, function(network, cable, radio)
    return radio or network.networking_enabled and (cable or not network.wifi_present)
end, false)

actions.add {
    id = "wifi",
    name = "Wi-Fi",
    icon = icons.wifi[4],
    group = "Switches",
    at = 1,
    kind = "panel",
    words = "network, wireless, internet, ethernet, dns, ip address, wifi password, wi-fi password, password, vpn",
    visible = mantle.network:map(function(network) return network.wifi_present end, false),
    on = wifi_on,
    toggle = function() mantle.network:set_wifi_enabled(not wifi_on:get()) end,
    run = function() ui.open_from_bar(KIND) end,
}
-- The same panel on a computer without Wi-Fi.
actions.add {
    id = "network",
    name = "Network",
    icon = icons.ethernet,
    group = "",
    at = 9,
    kind = "panel",
    words = "internet, ethernet, dns, ip address, vpn",
    visible = mantle.network:map(function(network) return not network.wifi_present end, false),
    run = function() ui.open_from_bar(KIND) end,
}

local function set_power(on)
    local network = mantle.network:get()
    if not network then return end
    if not on then
        if wired:get() or not network.wifi_present then
            mantle.network:set_networking_enabled(false)
        else
            mantle.network:set_wifi_enabled(false)
        end
        return
    end
    -- Networking comes back with Wi-Fi as it was, so a cable does not turn it on.
    if not network.networking_enabled then
        mantle.network:set_networking_enabled(true)
    elseif network.wifi_present and not network.wifi_enabled then
        mantle.network:set_wifi_enabled(true)
    end
end

-- Airplane mode is the last line where there is one, else the cable not in use, else the hidden network's.
local cable_off = mantle.network:map(function(network)
    return network.networking_enabled and network.ethernet_present and not network.ethernet_enabled
end, false)
local hidden_last = computed({ airplane.available, cable_off, join.hidden_open }, function(flight, cable, open)
    return not (flight or cable or open)
end)

local body = {
    panel_header {
        title = "Network",
        bottom = theme.spacing.lg,
        trailing = {
            panel_action_icon(icons.refresh, scan, { slot = "network-scan", spinning = scanning, visible = wifi_on }),
            toggle(power, set_power, "network-power"),
        },
    },
    top,
    -- Two or more adapters only: the list and its actions follow the chosen interface.
    segmented {
        slot = "network-device",
        options = mantle.network:map(function(network)
            return util.map(network.wifi_devices, function(candidate) return candidate.id end)
        end, {}),
        value = device:map(function(target)
            return target and target.id
        end),
        on_select = function(id)
            picked:set(id)
        end,
        visible = computed({ mantle.network, wifi_on }, function(network, radio)
            return radio and #network.wifi_devices > 1
        end, false),
    },
    -- It unfolds as the list gives up its row, so nothing below moves. The cross clears the error in the engine.
    reveal(rect { height = 0 }, column {
        width = "fill",
        min_height = ERROR_HEIGHT,
        padding = { top = theme.spacing.xs, bottom = theme.spacing.sm },
        children = { callout(util.label(mantle.network, function(network)
            local error = network.connect_error
            return error and string.format("Couldn't join %s. %s", error.ssid, util.sentence(error.message)) or ""
        end), { visible = true, on_dismiss = join.clear, slot = "network-error-dismiss" }) },
    }, failed, { slot = "network-error", spacing = 0 }),
    section_list(rows, LIST, access_point_row, {
        max_height = list_height,
        extra = computed({ asked_row, password.height }, function(ssid, height) return ssid ~= "" and height or 0 end),
        visible = computed({ wifi_on, any }, function(radio, listed) return radio and listed end),
    }),
    panel_empty_state(util.choose(scanning, "Looking for networks", "No other networks found"),
        -- Without a link the hero says it.
        computed({ wifi_on, any, wired, joined }, function(radio, listed, cable, ap)
            return radio and not listed and (cable or ap ~= nil)
        end)),
    -- The list skips networks broadcasting no SSID, so this row stands in for them and asks for the name.
    hidden(device, asked_in_fold, hidden_height, wifi_on, hidden_last),
    panel_empty_state(
        computed({ mantle.network, airplane.on }, function(network, flying)
            return flying and "Airplane mode is on"
                or network.networking_enabled and not network.wifi_present and "No Wi-Fi adapter found"
                or "Turn on to see networks"
        end, "NetworkManager is not responding"),
        -- A wired desktop with no Wi-Fi has nothing to report.
        computed({ wired, wifi_on }, function(cable, radio) return not cable and not radio end, true),
        { icon = icons.wifi_off }
    ),
    -- A cable that was disconnected here, or has none in it.
    panel_row {
        slot = "network-wired-connect",
        icon = icons.ethernet,
        title = "Ethernet",
        value = "Not connected",
        hint = "Connect",
        visible = cable_off,
        foot = util.choose(airplane.available, false, true),
        on_activate = function() mantle.network:set_ethernet_enabled(true) end,
    },
    panel_row {
        slot = "network-airplane",
        icon = icons.airplane,
        title = "Airplane mode",
        subtitle = util.choose(airplane.held, "Turned on by a switch on your computer", "Turns off Wi-Fi and Bluetooth"),
        top = theme.spacing.xs,
        foot = true,
        trailing = toggle(airplane.on, airplane.set, "network-airplane-switch"),
        visible = airplane.available,
    },
}

return {
    kind = KIND,
    spacing = 0,
    keyboard = computed({ join.asked, join.hidden_open, details.editing }, function(asked, typing, editing)
        return (asked ~= "" or typing or editing ~= "") and "exclusive" or "none"
    end),
    body = body,
}

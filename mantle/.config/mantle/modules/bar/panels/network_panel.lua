-- `layout::secure_submit` counts only reachable fields, so an `autofocus` name field arms
-- normally; `modules/shell/panel_host.lua` asks for the keyboard for both.
local section_list = require("components.section_list")
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local disclosure = require("lib.disclosure")
local cell = require("components.cell")
local glyph = require("components.glyph")
local toggle = require("components.toggle")
local panel_header = require("components.panel_header")
local connection_card = require("components.connection_card")
local panel_row = require("components.panel_row")
local section_header = require("components.section_header")
local panel_action_icon = require("components.panel_action_icon")
local panel_empty_state = require("components.panel_empty_state")
local spinner = require("components.spinner")
local action_button = require("components.action_button")
local input = require("components.input")
local callout = require("components.callout")
local ui = require("lib.ui_state")
local join = require("lib.network_join")
local network_dns = require("lib.network_dns")
local segmented = require("components.segmented")

local KIND = "network"

-- The device the list and actions target: the pick while it exists, else the primary (first).
-- `nil` without Wi-Fi hardware, where the flat actions report it.
local picked = state("network_device", "")
local device = computed({ mantle.network, picked }, function(network, id)
    local devices = (network and network.wifi_devices) or {}
    return util.find(devices, function(candidate)
        return candidate.id == id
    end) or devices[1]
end)

-- Payload order is connected, saved, then descending raw signal. The list re-sorts by tier. A hidden
-- network is scanned under an empty name, which only the joined one may keep.
local function access_points(target)
    return (target and target.available_networks) or {}
end

local function joined_point(target)
    return util.find(access_points(target), function(ap) return ap.active end)
end

local function detail_line(first, second)
    return first and second and (first .. " · " .. second) or first or second or ""
end

-- NetworkManager reports Mb/s, `nil` when unknown.
local function speed_text(mbps)
    return mbps and (mbps >= 1000 and string.format("%g Gb/s", mbps / 1000) or string.format("%d Mb/s", mbps))
end

local STRENGTH = { "Weak", "Fair", "Good", "Strong" }

local function radio_on(network)
    return network ~= nil and network.networking_enabled and network.wifi_present and network.wifi_enabled
end

-- Header subtitle, in priority order: an off stack speaks before its radios. No payload means
-- NetworkManager never answered.
local function state_line(network, target)
    if network == nil then
        return "Unavailable"
    end
    if not network.networking_enabled then
        return "Off"
    end
    local joining = util.joining_text(network.wifi_devices)
    if joining then
        return joining
    end
    if network.ssid == "Ethernet" then
        return "Ethernet connected"
    end
    if network.ssid then
        return "Connected to " .. network.ssid
    end
    if not network.wifi_enabled then
        return "Wi-Fi off"
    end
    return target and target.scanning and "Scanning…" or "Not connected"
end

local function header_glyph(network)
    if network == nil or not network.networking_enabled then
        return icons.wifi_off
    end
    if network.ssid == "Ethernet" then
        return icons.ethernet
    end
    return network.wifi_enabled and icons.wifi[4] or icons.wifi_off
end

-- The scanned list and the hidden-network row share one condition.
local radio_up_and_idle = computed({ mantle.network, join.hidden_join }, function(network, joining)
    return radio_on(network) and not joining
end, false)

-- `connect_error` stays until the next attempt, so the dismissal is view state.
local error_dismissed = disclosure.state("network_error_dismissed", false)

mantle.network:on_change(function(network, previous)
    if previous == nil then
        return
    end
    if network.connecting_ssid ~= nil and previous.connecting_ssid == nil then
        error_dismissed:set(false)
    elseif previous.connecting_ssid ~= nil and network.connecting_ssid == nil and network.connect_error == nil then
        -- An aborted join also clears `connecting_ssid` with no error, so success is the joining radio
        -- now holding that network, not the spinner stopping.
        local radio = util.find(previous.wifi_devices, function(candidate) return candidate.connecting_ssid ~= nil end)
        local joined = joined_point(radio and util.find(network.wifi_devices, function(candidate)
            return candidate.id == radio.id
        end))
        if joined ~= nil and joined.ssid == previous.connecting_ssid and ui.panel_is(KIND) then
            ui.close_panel()
        end
    end
end)

-- Connected, saved, then available. Within each, sort by tier, not
-- raw strength, so scan jitter cannot swap rows under the pointer.
local function before(left, right)
    if left.tier ~= right.tier then
        return left.tier > right.tier
    end
    return left.sort_name < right.sort_name
end

local rows = computed({ mantle.network, device }, function(network, target)
    local connecting = network and network.connecting_ssid
    local joining = target and util.wifi_joining(target)
    local sections = { saved = {}, available = {} }
    -- The joined network has the Wi-Fi card above the list.
    for _, ap in ipairs(util.filter(access_points(target), function(ap) return not ap.active and ap.ssid ~= "" end)) do
        local group = ap.saved and sections.saved or sections.available
        group[#group + 1] = {
            kind = "ap",
            ap = ap,
            key = "ap-" .. tostring(ap.ssid),
            tier = util.signal_tier(ap.strength),
            sort_name = tostring(ap.ssid):lower(),
            connecting = joining == ap.ssid,
            blocked = connecting ~= nil and connecting ~= ap.ssid,
        }
    end
    local out = {}
    for _, label in ipairs({ "saved", "available" }) do
        local group = sections[label]
        if #group > 0 then
            table.sort(group, before)
            out[#out + 1] = { kind = "header", label = label, key = "header-" .. label }
            table.move(group, 1, #group, #out + 1, out)
        end
    end
    return out
end, {})

-- The full fan as a track, since the tier glyphs' hairline outline vanishes at this size.
local function fan(tier, color)
    local box = connection_card.leading(icons.wifi[#icons.wifi], theme.INACTIVE, theme.wifi_fan_size)
    box.children[2] = glyph(util.lift(tier, function(level) return icons.wifi[level] end), color,
        theme.wifi_fan_size, connection_card.CENTRED)
    return box
end

local function access_point_row(entry)
    if entry.kind == "header" then
        return section_header(entry.label, entry.label == "available"
            and util.shown_when(device, function(target) return target.scanning end) or nil)
    end
    local ap, tier = entry.ap, entry.tier
    local slot = "network-ap-" .. tostring(ap.ssid)
    -- Only the faster bands are news; 2.4 GHz is the baseline every router has.
    local news = ap.band ~= "" and ap.band ~= "2.4 GHz" and ap.band or nil
    local subtitle
    if entry.connecting then
        subtitle = "Connecting…"
    elseif not ap.secure then
        subtitle = { { text = detail_line("Open · no password", news), color = theme.PEACH } }
    elseif ap.saved then
        subtitle = detail_line(news, STRENGTH[tier])
    else
        subtitle = news
    end

    return panel_row {
        slot = slot,
        leading = fan(tier, theme.FG),
        title = ap.ssid,
        subtitle = subtitle,
        opacity = entry.blocked and theme.opacity.disabled or nil,
        trailing = ap.saved and panel_action_icon(icons.trash, function()
            mantle.network:forget(ap.ssid)
        end, { slot = "network-forget-" .. tostring(ap.ssid), tint = theme.RED, visible = hover(slot) }) or nil,
        on_activate = not entry.blocked and function()
            -- `hidden` is required; scanned `available_networks` entries are not hidden.
            mantle.network:connect_device(ap.ssid, false, device:get().id)
        end or nil,
    }
end

-- `radio` prefixes its `_present`/`_enabled` fields and `set_*_enabled`; the card gets its power switch.
local function radio_card(radio, opts)
    opts.slot = "network-" .. radio .. "-card"
    opts.visible = mantle.network:map(function(network)
        return network.networking_enabled and network[radio .. "_present"]
    end, false)
    opts.trailing = toggle(mantle.network, function(network)
        return network[radio .. "_enabled"]
    end, function(on)
        mantle.network["set_" .. radio .. "_enabled"](mantle.network, on)
    end, opts.slot .. "-power")
    return connection_card.card(opts)
end

local joined = device:map(joined_point)
local function joined_text(read, fallback)
    return computed({ joined, mantle.network }, function(ap, network)
        return ap and read(ap, util.signal_tier(ap.strength)) or fallback and fallback(network) or ""
    end, "")
end

-- ## DNS
-- Each card's profile carries its own servers. One editor at a time: `dns_editing` names the card
-- whose Custom field is open, and the panel takes the keyboard for it.
local dns_editing = disclosure.state("network_dns_editing", "")
local dns_error = disclosure.state("network_dns_error", "")

-- One group under the card's facts: the servers in use, the picker, the field behind Custom and
-- NetworkManager's refusal. `live` is the device's servers, the router's included.
local function dns(which, profile, live)
    local editing = dns_editing:map(function(current) return current == which end)
    local function apply(choice, lists)
        local target = profile:get()
        if target then
            mantle.network:update_profile(target.uuid, network_dns.edit(target, choice, lists))
            mantle.network:reapply_profile(target.uuid)
        end
    end
    local function submit(text)
        local lists, bad = network_dns.parse(text)
        if not lists then
            dns_error:set(bad == "" and "Enter at least one server" or string.format("“%s” is not an IP address", bad))
            return
        end
        dns_editing:set("")
        apply("Custom", lists)
    end
    local refused = computed({ mantle.network_profiles, profile }, function(state, target)
        local error = state and state.error
        return error and target and error.uuid == target.uuid and error.message or ""
    end, "")
    return column {
        width = "fill",
        spacing = theme.spacing.xs,
        children = {
            connection_card.facts({ { "DNS", computed({ profile, live }, network_dns.summary, "--") } }),
            segmented {
                slot = "network-dns-" .. which,
                height = theme.control.sm,
                options = network_dns.CHOICES,
                value = computed({ profile, editing }, function(target, open)
                    return open and "Custom" or network_dns.choice(target)
                end),
                on_select = function(choice)
                    dns_error:set("")
                    dns_editing:set(choice == "Custom" and which or "")
                    if choice ~= "Custom" then
                        apply(choice)
                    end
                end,
            },
            -- Built on each open, so `initial_text` seeds the field with the servers saved by then.
            column {
                width = "fill",
                spacing = theme.spacing.xs,
                children = editing:map(function(open)
                    return open and {
                        input {
                            error = dns_error,
                            field = textfield {
                                autofocus = true,
                                accessible_name = "DNS servers",
                                font_size = theme.font.xs,
                                placeholder = "Servers, such as 9.9.9.9, 2620:fe::fe",
                                initial_text = table.concat(network_dns.servers(profile:get()), ", "),
                                on_change = function() dns_error:set("") end,
                                on_submit = submit,
                                on_cancel = function() dns_editing:set("") end,
                            },
                        },
                        cell("Enter saves · Esc cancels", theme.DIM, theme.font.xs),
                    } or {}
                end),
            },
            callout(icons.warning, refused),
        },
    }
end

local wifi_dns = dns("wifi", computed({ mantle.network_profiles, joined }, function(state, ap)
    return ap and network_dns.active_profile(state, "wifi", ap.ssid)
end), device:map(function(target) return target and target.dns or {} end))

local wifi_card = radio_card("wifi", {
    leading = fan(joined:map(function(ap) return util.signal_tier(ap and ap.strength or 0) end),
        joined:map(function(ap) return ap and theme.ACCENT or theme.DIM end)),
    title = joined_text(function(ap) return ap.ssid end, function() return "Wi-Fi" end),
    -- An association still getting an address is joined but not yet connected.
    subtitle = computed({ joined_text(function(ap, tier)
        return detail_line(detail_line("Wi-Fi", ap.band ~= "" and ap.band or nil), STRENGTH[tier])
    end, function(network)
        return network.wifi_enabled and "Not connected" or "Off"
    end), device }, function(text, target)
        return util.joining_text({ target }) or text
    end, ""),
    connected = joined:map(function(ap) return ap ~= nil end),
    expanded = disclosure.state("network_details_open", false),
    -- Band and strength are in the subtitle already.
    details = {
        connection_card.facts({
            { "Signal",     joined_text(function(ap) return ap.strength .. "%" end) },
            { "Security",   joined_text(function(ap) return ap.secure and "Secured" or "Open" end) },
            { "IP address", device:map(function(target) return target and target.wifi_ip or "--" end) },
        }),
        wifi_dns,
    },
    actions = {
        forget = function()
            local ap = joined:get()
            if ap then
                mantle.network:forget(ap.ssid)
            end
        end,
        disconnect = function()
            mantle.network:disconnect_wifi_device(device:get().id)
        end,
    },
})

local wired = mantle.network:map(function(network)
    return network.ethernet_enabled and {
        ip = network.ethernet_ip or "--",
        speed = speed_text(network.ethernet_speed) or "--",
    } or nil
end)
local ethernet_dns = dns("ethernet", mantle.network_profiles:map(function(state)
    return network_dns.active_profile(state, "ethernet")
end), mantle.network:map(function(network) return network.ethernet_dns end))
local ethernet_card = radio_card("ethernet", {
    leading = connection_card.leading(icons.ethernet, util.choose(wired, theme.ACCENT, theme.DIM)),
    title = "Ethernet",
    subtitle = wired:map(function(link)
        return link and detail_line("Connected", link.speed) or "Not connected"
    end),
    connected = wired:map(function(link) return link ~= nil end),
    expanded = disclosure.state("network_wired_open", false),
    details = {
        connection_card.facts({ { "IP address", wired:map(function(link) return link and link.ip or "--" end) } }),
        ethernet_dns,
    },
})

-- ## The credential sheet
-- One sheet walks a join from a typed name through the wait to the password, retitled at each step:
-- a form per row would put a `secure_submit` field in every one. `lib/network_join.lua`'s
-- `credential_step` says which step is on screen, `hidden_join` whether the list stands aside.
local step = join.credential_step

local function during(name)
    return step:map(function(current)
        return current == name
    end)
end

-- A failure keeps the sheet up here, rather than returning the error to the row it came from.
local sheet_title = util.bold(computed({ step, join.hidden_ssid, mantle.network }, function(current, name, network)
    local target = (network and network.password_ssid) or name
    if current == "name" then
        return "Hidden network"
    elseif current == "waiting" then
        return string.format("Connecting to “%s”", target)
    elseif current == "failed" then
        return string.format("Could not join “%s”", target)
    end
    return string.format("Connect to “%s”", target)
end, "Connect to “”"))

local error_message = util.label(mantle.network, function(network)
    return network.connect_error and network.connect_error.message or ""
end)

-- On the picked adapter; without one the flat action reports the missing hardware.
local function join_hidden(name)
    local target = device:get()
    if target then
        mantle.network:connect_device(name, true, target.id)
    else
        mantle.network:connect(name, true)
    end
end

-- Enter, or Next. `hidden = true` makes the Supervisor write `802-11-wireless.hidden` and treat the
-- target as secured, since a network it cannot see is one it cannot ask about: either a saved
-- profile answers or `password_ssid` comes back and this sheet asks for the rest. The name is kept
-- for the title and Retry. Submitting nothing is not an attempt to join "".
local function submit_hidden_name()
    local name = util.trim(join.hidden_draft:get())
    if name == "" then
        return
    end
    join.hidden_ssid:set(name)
    join_hidden(name)
end

-- An open scans now and every 10 s after; a close cancels. Cancelling first keeps a quick close and
-- reopen from running two.
---@type TimerHandle?
local rescan = nil

local function tick()
    local target = device:get()
    if not radio_on(mantle.network:get()) then
        return
    elseif target then
        mantle.network:scan_device(target.id)
    else
        mantle.network:scan()
    end
end

ui.panel_showing(KIND):on_change(function(showing)
    if rescan ~= nil then
        rescan:cancel()
        rescan = nil
    end
    if showing then
        rescan = interval(10000, tick)
        tick()
    else
        join.clear_network_prompts()
    end
end)

local body = {
    panel_header {
        title = "Network",
        icon = mantle.network:map(header_glyph, header_glyph()),
        active = mantle.network:map(function(network)
            return network.networking_enabled
        end, false),
        subtitle = computed({ mantle.network, device }, state_line, state_line()),
        trailing = {
            -- Controls the whole stack; off hides the radio cards.
            toggle(mantle.network, function(network)
                return network.networking_enabled
            end, function(new_value)
                mantle.network:set_networking_enabled(new_value)
            end, "network-power"),
        },
    },
    wifi_card,
    ethernet_card,
    -- Two or more adapters only: the list and its actions follow the chosen interface.
    segmented {
        slot = "network-device",
        options = mantle.network:map(function(network)
            local ids = {}
            for _, candidate in ipairs(network.wifi_devices) do
                ids[#ids + 1] = candidate.id
            end
            return ids
        end, {}),
        value = device:map(function(target)
            return target and target.id
        end),
        on_select = function(id)
            picked:set(id)
        end,
        visible = mantle.network:map(function(network)
            return network.networking_enabled and #network.wifi_devices > 1
        end, false),
    },
    -- Dismissed until the next open or attempt; yields to the sheet so a failure never shows twice.
    callout(icons.warning, error_message, {
        visible = computed({ mantle.network, step, error_dismissed }, function(network, current, dismissed)
            return current == "" and not dismissed
                and network ~= nil and network.connect_error ~= nil and network.connecting_ssid == nil
        end, false),
        trailing = panel_action_icon(icons.close, function()
            error_dismissed:set(true)
        end, { slot = "network-error-dismiss", tint = theme.RED }),
    }),
    -- Typed passwords never reach this VM: `mask_character` plus `secure_submit` keeps keystrokes in
    -- a native buffer and sends a `("network", "connect")` envelope, so `submits_secure = true` is the only
    -- password path. The engine focuses a surface's *sole* secure field and refuses to guess between
    -- two, so the name field is plain; only shown fields are armed, letting each step take the
    -- keyboard while the other is down.
    column {
        width = "fill",
        spacing = theme.spacing.sm,
        visible = step:map(function(current)
            return current ~= ""
        end),
        children = {
            cell(sheet_title, theme.FG, theme.font.sm, { width = "fill" }),
            -- `autofocus` rather than a click: `panel_host` turns keyboard `exclusive` on the same
            -- edge. The draft is stored per keystroke because Next has no other way to read it.
            input {
                visible = during("name"),
                field = textfield {
                    autofocus = true,
                    placeholder = "Network name",
                    on_change = function(typed)
                        join.hidden_draft:set(typed or "")
                    end,
                    on_submit = submit_hidden_name,
                    -- Escape empties the field and releases the keyboard; take the sheet down too.
                    on_cancel = join.clear_network_prompts,
                },
            },
            input {
                visible = during("password"),
                field = textfield {
                    placeholder = "Password",
                    mask_character = "•",
                    secure_submit = { capability = "network", action = "connect" },
                    on_cancel = join.cancel_network_join,
                },
            },
            row {
                spacing = theme.spacing.xs,
                align_v = "center",
                visible = during("waiting"),
                children = { spinner(during("waiting"), theme.icon.md), cell("Connecting…", theme.DIM, theme.font.xs) },
            },
            -- Under the field, not at the card's top: the error belongs to the network being asked
            -- about. A password step carries one when NetworkManager rejected the last key.
            callout(icons.warning, error_message, {
                visible = computed({ step, mantle.network }, function(current, network)
                    return current == "failed"
                        or (current == "password" and network ~= nil and network.connect_error ~= nil)
                end, false),
            }),
            row {
                width = "fill",
                align_h = "end",
                spacing = theme.spacing.sm,
                children = {
                    action_button("Cancel", join.cancel_network_join, "network-sheet-cancel", { tone = "quiet" }),
                    action_button("Next", submit_hidden_name, "network-sheet-next", {
                        tone = "accent",
                        visible = during("name"),
                        disabled = join.hidden_draft:map(function(draft)
                            return util.trim(draft) == ""
                        end),
                    }),
                    -- No `on_activate`: its click *is* the field's Enter, the only path a password
                    -- has out of the Renderer.
                    action_button("Connect", nil, "network-sheet-connect",
                        { tone = "accent", submits_secure = true, visible = during("password") }),
                    -- A failed attempt leaves no pending intent, so Retry is a fresh join.
                    action_button("Retry", function()
                        join_hidden(join.hidden_ssid:get())
                    end, "network-sheet-retry", { tone = "accent", glyph = icons.warning, visible = during("failed") }),
                },
            },
        },
    },
    -- The sheet replaces the list during a hidden join rather than stacking above it.
    section_list(rows, "network_aps", access_point_row, radio_up_and_idle),
    -- The list skips networks broadcasting no SSID, so this row stands in for them and asks for the
    -- name. It leaves with the list while the sheet is asking.
    panel_row {
        slot = "network-hidden",
        leading = connection_card.leading(icons.plus, theme.DIM),
        title = "Join hidden network…",
        color = theme.DIM,
        visible = radio_up_and_idle,
        on_activate = join.open_hidden_prompt,
    },
    panel_empty_state(
        computed({ mantle.network, device }, function(network, target)
            if network == nil then
                return "NetworkManager is not responding"
            elseif not network.networking_enabled then
                return "Turn on networking to see networks"
            elseif not network.wifi_present then
                return "No Wi-Fi adapter found"
            elseif not network.wifi_enabled then
                return "Turn on Wi-Fi to see networks"
            elseif target and target.scanning then
                return "Looking for networks…"
            end
            return "No networks found"
        end, "NetworkManager is not responding"),
        -- A wired desktop with no Wi-Fi has nothing to report.
        computed({ mantle.network, device, join.hidden_join }, function(network, target, joining)
            if network ~= nil and not network.wifi_present and network.ethernet_enabled then
                return false
            end
            return not radio_on(network) or (not joining
                and not util.find(access_points(target), function(ap) return ap.active or ap.ssid ~= "" end))
        end, true)
    ),
}

return {
    kind = KIND,
    width = theme.panel_width,
    keyboard = computed({ join.credential_step, dns_editing }, function(step, editing)
        return (step ~= "" or editing ~= "") and "exclusive" or "none"
    end),
    body = body,
}

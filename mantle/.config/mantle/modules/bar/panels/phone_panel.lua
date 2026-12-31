-- KDE Connect devices through `mantle.android_connect`: the linked phone as the panel's hero with its verbs, or a
-- row each when there are several, so two phones never share one set of controls. Opening the panel broadcasts,
-- so a phone that dropped off answers again.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local battery_lib = require("lib.battery")
local disclosure = require("lib.disclosure")
local ui_state = require("lib.ui_state")
local settings = require("lib.settings")
local actions = require("lib.actions")
local panel_header = require("components.panel_header")
local hero = require("components.hero")
local tile = require("components.tile")
local meter = require("components.meter")
local callout = require("components.callout")
local section_list = require("components.section_list")
local panel_row = require("components.panel_row")
local panel_action_icon = require("components.panel_action_icon")
local action_button = require("components.action_button")

local KIND = "phone"
local android = mantle.android_connect

-- The pressed action's key (`"<id>:ring"`, `"search"`) while its feedback shows, one at a time.
local flash = state("phone_flash", "")
-- A reload drops the timer below but keeps the named value.
flash:set("")
local flash_timer
local function flash_for(key, ms)
    if flash_timer then
        flash_timer:cancel()
    end
    flash:set(key)
    flash_timer = timer(ms, function()
        flash_timer = nil
        flash:set("")
    end)
end
local searching = util.is(flash, "search")
-- A broadcast asks every phone in range to answer; no answer looks the same as no phone.
local function search()
    flash_for("search", 3000)
    android:broadcast()
end
ui_state.panel_showing(KIND):on_change(function(showing)
    if showing and flash:get() ~= "start" then search() end
end)
-- A mount answers its button, whichever way it went, and the daemon its start.
android:on_change(function(state)
    for _, device in ipairs(state.devices) do
        if (device.mounted or device.browse_error) and flash:get() == device.id .. ":browse" then
            flash:set("")
        end
    end
    if state.available and flash:get() == "start" then
        flash:set("")
        android:broadcast()
    end
end)

local DEVICE_ICONS = {
    phone = icons.device.phone,
    tablet = icons.device.tablet,
    laptop = icons.device.computer,
    desktop = icons.display,
    tv = icons.television,
}

local function device_icon(device)
    return DEVICE_ICONS[device.device_type] or icons.device.phone
end

local function is_linked(device)
    return device.paired and not device.pairing_requested and (device.reachable or device.reconnecting)
end
-- Sorted, for the bar glyph too.
local function linked(state)
    return util.sorted_by_name(util.filter(state.devices, is_linked))
end

-- Cargo's folder is on the session's `PATH` only for what the compositor starts.
local WITH_CARGO = 'PATH="${CARGO_HOME:-$HOME/.local/share/cargo}/bin:$PATH"; '

-- KDE Connect is installed, runs, or has linked a phone: a stopped one can be started from here.
local known = state("phone_known", false)
process.capture("sh", { "-c", WITH_CARGO .. 'command -v kdeconnect-service >/dev/null'
    .. ' || [ -s "${XDG_CONFIG_HOME:-$HOME/.config}/kdeconnect/trusted_devices" ]' },
    function(_, code) if code then known:set(code == 0 or known:get()) end end)
local usable = computed({ android, known }, function(state, is_known) return state.available or is_known end, false)

local available = android:map(function(state) return state.available end, false)
local phones = android:map(function(state) return state.available and linked(state) or {} end, {})

-- `normal` is the colour above the thresholds.
local function battery_colour(level, charging, normal)
    return charging and theme.GREEN or battery_lib.tint(level, normal)
end

-- ## Linked phones
local SIGNAL = { [0] = "no", "weak", "fair", "good", "strong" }

local function status(device)
    if not device then
        return ""
    elseif device.reconnecting then
        return "Reconnecting to apply the change"
    end
    local parts = {}
    local function add(words, color)
        if #parts > 0 then
            parts[#parts + 1] = { text = ", " }
        else
            words = words:gsub("^%l", string.upper)
        end
        parts[#parts + 1] = { text = words, color = color }
    end
    if device.mounted then add("files open") end
    if device.battery then
        add("battery " .. device.battery .. "%", battery_colour(device.battery, device.charging))
    end
    if device.charging then add("charging") end
    if device.signal_strength and not device.mounted then add(SIGNAL[math.min(device.signal_strength, 4)] .. " signal") end
    if #parts == 0 then add("connected") end
    return parts
end

-- Neither ring nor clipboard reports back, so a press shows for a moment. A mount takes seconds and
-- shows until `mounted` or `browse_error` arrives, or 15 s for a daemon that answers neither.
-- KDE Connect has no way to stop a ring from here: a second request rings again.
local function device_actions(item, live)
    local id = item.id
    local busy = live:map(function(device) return device == nil or device.reconnecting end)
    local tiles = {}
    local function add(verb, props)
        props.slot = "phone-" .. verb .. "-" .. id
        props.disabled = busy
        props.size = "plain"
        tiles[#tiles + 1] = tile(props)
    end
    local function pressed(verb) return util.is(flash, id .. ":" .. verb) end
    -- A switched-off plugin takes its button with it, since the daemon refuses the action.
    if item.rings then
        add("ring", {
            icon = icons.ring,
            label = util.choose(pressed("ring"), "Ringing", "Ring"),
            selected = pressed("ring"),
            on_activate = function()
                flash_for(id .. ":ring", 3000)
                android:ring(id)
            end,
        })
    end
    if item.clipboard then
        local sent = pressed("clipboard")
        add("clipboard", {
            icon = util.choose(sent, icons.check, icons.clipboard_send),
            label = util.choose(sent, "Sent", "Send clipboard"),
            selected = sent,
            on_activate = function()
                flash_for(id .. ":clipboard", 2000)
                android:share_clipboard(id)
            end,
        })
    end
    if item.files then
        local mounted = live:map(function(device) return device ~= nil and device.mounted end)
        add("browse", {
            icon = util.choose(mounted, icons.eject, icons.folder_open),
            label = computed({ mounted, pressed("browse") }, function(open, opening)
                return open and "Close files" or opening and "Opening" or "Browse files"
            end),
            selected = pressed("browse"),
            on_activate = function()
                if mounted:get() then
                    android:unmount(id)
                elseif flash:get() ~= id .. ":browse" then
                    flash_for(id .. ":browse", 15000)
                    android:browse(id)
                end
            end,
        })
    end
    return row { width = "fill", spacing = theme.spacing.sm, visible = #tiles > 0, children = tiles }
end

local open_id = disclosure.state("phone_open", "")

local function enabled(device, plugin)
    return util.find(device.disabled_plugins, function(off) return off == plugin end) == nil
end

local items = phones:map(function(devices)
    return util.map(devices, function(device)
        return {
            id = device.id,
            name = device.name,
            icon = device_icon(device),
            solo = #devices == 1,
            rings = enabled(device, "findmyphone"),
            clipboard = enabled(device, "clipboard"),
            files = enabled(device, "sftp"),
        }
    end)
end)

-- The phone the bar shows, for a verb its settings may have switched off.
local function with_phone(plugin, words, run)
    return function()
        local phone = util.sorted_by_name(util.filter((android:get() or {}).devices, function(device)
            return device.paired and device.reachable
        end))[1]
        if not phone then
            return "No phone is linked"
        elseif not enabled(phone, plugin) then
            return "That is switched off in the phone's settings"
        end
        run(phone.id)
        return words and string.format(words, phone.name)
    end
end
actions.add {
    id = "ring",
    name = "Ring my phone",
    icon = icons.ring,
    group = "Phone",
    at = 1,
    words = "find my phone, lost phone",
    visible = available,
    run = with_phone("findmyphone", "%s is ringing", function(id) android:ring(id) end),
}
actions.add {
    id = "send-clipboard",
    name = "Send clipboard",
    icon = icons.clipboard_send,
    group = "Phone",
    at = 2,
    words = "phone, copy",
    visible = available,
    run = with_phone("clipboard", "Sent to %s", function(id) android:share_clipboard(id) end),
}
actions.add {
    id = "browse-files",
    name = "Browse files",
    icon = icons.folder_open,
    group = "Phone",
    at = 3,
    words = "phone files",
    visible = available,
    run = with_phone("sftp", nil, function(id) android:browse(id) end),
}
actions.add {
    id = "phone",
    name = "Phone",
    icon = icons.phone_link,
    group = "",
    at = 5,
    kind = "panel",
    words = "kde connect",
    visible = available,
    run = function() ui_state.open_from_bar(KIND) end,
}

-- The daemon does not say which phone a file goes to.
local progress = android:map(function(state) return state.transfer_progress or -1 end, -1)
local sending = progress:map(function(percent) return percent >= 0 end)
-- In the middle of the hero's own `gap`, so what is below holds still.
local function transfer(gap)
    local below = (gap - theme.meter_height) // 2
    return column {
        width = "fill",
        visible = sending,
        margin = { top = -theme.meter_height - below, bottom = below },
        children = { meter(progress, theme.ACCENT) },
    }
end
local function sending_or(words)
    return computed({ progress, words }, function(percent, otherwise)
        return percent >= 0 and string.format("Sending file, %d%%", percent) or otherwise
    end)
end

local function linked_phone(item)
    local id = item.id
    local live = phones:map(function(devices)
        return util.find(devices, function(device) return device.id == id end)
    end)
    local trouble = callout(live:map(function(device)
        return device and device.browse_error and "Couldn't open its files. " .. util.sentence(device.browse_error) or ""
    end), { bottom = theme.spacing.sm })
    if item.solo then
        return column {
            width = "fill",
            children = {
                hero { fit = "phone-" .. id, icon = item.icon, title = item.name, detail = sending_or(live:map(status)) },
                transfer(theme.spacing.xl),
                trouble,
                device_actions(item, live),
            },
        }
    end
    local expanded = util.is(open_id, id)
    return panel_row {
        slot = "phone-linked-" .. id,
        icon = item.icon,
        title = util.bold(util.name(item.name)),
        subtitle = live:map(status),
        expanded = expanded,
        on_activate = function() open_id:set(expanded:get() and "" or id) end,
        details = column {
            width = "fill",
            padding = { top = theme.spacing.xs, bottom = theme.spacing.md },
            children = { trouble, device_actions(item, live) },
        },
    }
end

local starting = util.is(flash, "start")
local function start()
    flash_for("start", 10000)
    process.detach("sh", { "-c", WITH_CARGO .. "exec kdeconnect-service" })
end
-- Paired but not here, which the panel is about while no phone is linked.
local away = android:map(function(state)
    local paired = #linked(state) == 0 and
        util.filter(util.sorted_by_name(state.devices), function(device)
            return device.paired and not device.pairing_requested
        end) or {}
    return util.find(paired, function(device) return device.device_type == "phone" end) or paired[1] or false
end, false)
-- With no phone linked: `{ title, detail, live }`, `live` for the Settings sidebar.
local unlinked = computed({ android, away, starting, usable, searching },
    function(state, lost, is_starting, is_usable, looking)
        if not state.available then
            return is_starting and { "No phone", "Starting KDE Connect", "Starting" }
                or is_usable and { "No phone", "KDE Connect is not running", "KDE Connect is off" }
                or { "No phone", "Install kdeconnect-service to link a phone", "Not installed" }
        elseif lost then
            return { lost.name, "Out of reach. Open KDE Connect on it to link again", "Out of reach" }
        end
        local asked = util.find(state.devices, function(device) return device.pairing_requested end)
        return { "No phone", asked and "Accept only a device you are pairing right\u{A0}now"
        or looking and "Looking for phones" or "Open KDE Connect on your phone to link", "No phone" }
    end, { "No phone", "", "No phone" })

local function forget_button(slot, id_of)
    return action_button("Forget", function() android:unpair(id_of()) end, slot, { confirm = "Forget?" })
end
local ANSWERS = {
    start = action_button("Start", start, "phone-start", { tone = "main" }),
    forget = forget_button("phone-forget", function() return away:get().id end),
}
local answer = computed({ available, usable, starting, away }, function(running, is_usable, is_starting, lost)
    return running and (lost and "forget" or "") or is_usable and not is_starting and "start" or ""
end, "")
local missing = hero {
    fit = "phone-missing",
    icon = icons.phone_link_off,
    title = unlinked:map(function(held) return held[1] end),
    detail = unlinked:map(function(held) return held[2] end),
    detail_lines = 2,
    action = row {
        visible = answer:map(function(name) return name ~= "" end),
        children = answer:map(function(name) return { ANSWERS[name] } end),
    },
    bottom = 0,
}
-- With several linked, the hero counts them and the rows below name them.
local summary = column {
    width = "fill",
    children = items:map(function(devices)
        if #devices == 0 then
            return { missing }
        elseif #devices == 1 then
            return {}
        end
        return { hero {
            icon = icons.phone_link,
            title = sending_or(#devices .. " connected"),
        }, transfer(theme.spacing.xl) }
    end),
}

-- ## Every other device
-- Requests first, as they lapse; then paired phones out of reach. An unpaired device out of reach has nothing to
-- offer.
local rows = computed({ android, away }, function(state, lost)
    if not state.available then return {} end
    local requests, paired, near = {}, {}, {}
    for _, device in ipairs(util.sorted_by_name(state.devices)) do
        local kind = device.pairing_requested and "request"
            or device.paired and not is_linked(device) and "away"
            or not device.paired and device.reachable and (device.pairing_sent and "sent" or "near")
        local group = kind == "request" and requests or kind == "away" and paired or near
        if kind and device.id ~= (lost and lost.id) then
            group[#group + 1] = {
                kind = kind,
                device = device,
                key = "device-" .. device.id,
                height = kind ~= "near" and theme.control.xl or nil,
            }
        end
    end
    local out = {}
    util.add_section(out, "Pairing requests", requests)
    util.add_section(out, #paired > 0 and "Other devices" or "Nearby", util.concat(paired, near))
    return out
end, {})

local LINES = { request = "Wants to pair", away = "Out of reach", sent = "Accept on the device" }

local function device_row(item)
    local id = item.device.id
    local controls, pair
    if item.kind == "request" then
        controls = {
            action_button("Decline", function() android:reject_pairing(id) end, "phone-decline-" .. id),
            action_button("Accept", function() android:accept_pairing(id) end, "phone-accept-" .. id, { tone = "main" }),
        }
    elseif item.kind == "away" then
        controls = { forget_button("phone-unpair-" .. id, function() return id end) }
    elseif item.kind == "sent" then
        -- `unpair` withdraws the request; the daemon reports no rejection, so the engine lapses it at 30 s.
        controls = { action_button("Cancel", function() android:unpair(id) end, "phone-cancel-" .. id) }
    else
        pair = function() android:pair(id) end
        controls = { action_button("Pair", pair, "phone-pair-" .. id, { size = "small" }) }
    end
    return panel_row {
        icon = device_icon(item.device),
        title = item.device.name,
        subtitle = LINES[item.kind],
        trailing = row { spacing = theme.spacing.sm, align_v = "center", children = controls },
        slot = "phone-device-" .. id,
        on_activate = pair,
    }
end

local body = {
    panel_header {
        title = "Phone",
        bottom = theme.spacing.lg,
        trailing = {
            panel_action_icon(icons.refresh, search, { slot = "phone-search", spinning = searching, visible = available }),
        },
    },
    summary,
    list {
        width = "fill",
        items = items,
        each = linked_phone,
        key = function(item) return item.id .. (item.solo and "-solo" or "") end,
    },
    column {
        width = "fill",
        margin = { top = theme.spacing.xl },
        visible = rows:map(function(out) return #out > 0 end),
        children = { section_list(rows, "phone_devices", device_row) },
    },
    panel_row {
        slot = "phone-settings",
        icon = icons.settings,
        title = "Phone settings",
        top = theme.spacing.xs,
        foot = true,
        chevron = true,
        visible = available,
        on_activate = function() settings.open("phone") end,
    },
}

return {
    kind = KIND,
    spacing = 0,
    body = body,
    linked = linked,
    is_linked = is_linked,
    device_icon = device_icon,
    status = status,
    sending_or = sending_or,
    usable = usable,
    start = start,
    away = away,
    unlinked = unlinked,
    starting = starting,
}

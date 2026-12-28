-- KDE Connect devices through `mantle.android_connect`. Each linked device is a card with its own
-- actions, so two phones never share one ambiguous set of controls. Opening the panel broadcasts,
-- so a phone that dropped off answers again.
local section_list = require("components.section_list")
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local glyph = require("components.glyph")
local connection_card = require("components.connection_card")
local action_button = require("components.action_button")
local section_header = require("components.section_header")
local panel_header = require("components.panel_header")
local panel_row = require("components.panel_row")
local panel_action_icon = require("components.panel_action_icon")
local panel_empty_state = require("components.panel_empty_state")
local spinner = require("components.spinner")
local panel_card = require("components.panel_card")
local icon_button = require("components.icon_button")
local cell = require("components.cell")
local meter = require("components.meter")
local segmented = require("components.segmented")
local disclosure = require("lib.disclosure")
local input = require("components.input")
local ui_state = require("lib.ui_state")

local KIND = "phone"
local android = mantle.android_connect

ui_state.panel_showing(KIND):on_change(function(showing)
    if showing then
        android:broadcast()
    end
end)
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

-- A linked device's feature chips. A chip flips `disabled_plugins`, which drops the connection so the
-- device learns it. Clipboard is one radio over two settings above them: "Off" is the plugin, and
-- "Manual" or "Auto" is the daemon's own `autoShare`, which needs no reconnect.
local PLUGINS = {
    { label = "Alerts",  plugin = "notification", icon = icons.bell },
    { label = "Media",   plugin = "mpris",        icon = icons.media },
    { label = "Calls",   plugin = "telephony",    icon = icons.phone },
    { label = "Find",    plugin = "findmyphone",  icon = icons.ring },
    { label = "Browse",  plugin = "sftp",         icon = icons.folder_open },
    { label = "Receive", plugin = "share",        icon = icons.download },
}
local CLIPBOARD_MODES = { "Off", "Manual", "Auto" }

local function enabled(device, plugin)
    return util.find(device.disabled_plugins, function(off) return off == plugin end) == nil
end

local function clipboard_mode(device)
    return not enabled(device, "clipboard") and "Off" or device.clipboard_auto_share and "Auto" or "Manual"
end

-- The device whose settings are open, or `""`.
local settings_for = disclosure.state("phone_settings_for", "")

-- The add-command form and its two drafts. `panel_host` hands the bar the keyboard while it is open.
local adding = disclosure.state("phone_command_adding", false)
local command_name = disclosure.state("phone_command_name", "")
local command_line = disclosure.state("phone_command_line", "")

local function close_form()
    adding:set(false)
    command_name:set("")
    command_line:set("")
end

local function submit_command()
    local name, line = util.trim(command_name:get()), util.trim(command_line:get())
    if name ~= "" and line ~= "" then
        android:add_command(name, line)
        close_form()
    end
end

-- Enter empties a field and then reports "", so a form not ready to send gets its text back, that
-- one report is skipped, and typing moves to the empty field.
local name_field, line_field = focus_target("phone-command-name"), focus_target("phone-command-line")
local restored = false
local function draft_change(draft)
    return function(typed)
        if restored then
            restored = false
            return
        end
        draft:set(typed or "")
    end
end
local function enter(field, other)
    return function(text)
        submit_command()
        if adding:get() then
            restored = true
            field:set_text(text)
            if util.trim(text) ~= "" then other:request() end
        end
    end
end

local GROUPS = {
    { key = "request",   label = "Pairing requests" },
    { key = "paired",    label = "Paired" },
    { key = "available", label = "Available" },
}

-- An unpaired device that went out of reach has nothing to offer, so it has no group.
local function group_of(device)
    if device.pairing_requested then
        return "request"
    elseif device.paired then
        return (device.reachable or device.reconnecting) and "linked" or "paired"
    end
    return device.reachable and "available" or nil
end

local function by_name(left, right)
    local a, b = left.name:lower(), right.name:lower()
    if a ~= b then
        return a < b
    end
    return left.id < right.id
end

-- Paired and reachable devices, sorted, for the bar glyph and the header line.
local function linked(state)
    local out = {}
    for _, device in ipairs(state.devices) do
        if group_of(device) == "linked" then
            out[#out + 1] = device
        end
    end
    table.sort(out, by_name)
    return out
end

local function state_line(state)
    if not state.available then
        return "KDE Connect is not running"
    end
    if state.transfer_progress then
        return string.format("Sending file · %d%%", state.transfer_progress)
    end
    local devices = linked(state)
    local first = devices[1]
    if first == nil then
        return "No device linked"
    end
    return #devices > 1 and string.format("%d devices connected", #devices) or first.name .. " connected"
end

local rows = computed({ android, adding }, function(state, form_open)
    local grouped = {}
    for _, device in ipairs(state.devices) do
        local key = group_of(device)
        if key then
            grouped[key] = grouped[key] or {}
            table.insert(grouped[key], device)
        end
    end
    local out = {}
    for _, group in ipairs(GROUPS) do
        local devices = grouped[group.key]
        if devices then
            table.sort(devices, by_name)
            out[#out + 1] = { kind = "header", label = group.label, key = "header-" .. group.key }
            for _, device in ipairs(devices) do
                out[#out + 1] = { kind = group.key, device = device, key = "device-" .. device.id }
            end
        end
    end
    -- One list for every paired device, so it follows the devices rather than living under one.
    if state.available then
        out[#out + 1] = { kind = "header", label = "Phone commands", key = "header-commands" }
        local commands = table.move(state.commands, 1, #state.commands, 1, {})
        table.sort(commands, by_name)
        for _, command in ipairs(commands) do
            out[#out + 1] = { kind = "command", command = command, key = "command-" .. command.id }
        end
        out[#out + 1] = { kind = "add_command", open = form_open, key = "add-command" }
        if form_open then
            out[#out + 1] = {
                kind = "command_form",
                height = 3 * theme.control.md + 2 * theme.spacing.xs,
                key = "command-form",
            }
        end
    end
    return out
end, {})
-- Linked phones sit above the list as cards, so it scrolls only rows of one height.
local cards = computed({ android, settings_for }, function(state, open_for)
    local devices = linked(state)
    local out = {}
    for _, device in ipairs(devices) do
        out[#out + 1] = { device = device, open = open_for == device.id, solo = #devices == 1 }
    end
    return out
end, {})

-- `normal` is the colour above the thresholds: the accent here, plain ink in the bar, whose accent
-- ring means a panel is open.
local function battery_colour(level, charging, normal)
    return charging and theme.GREEN or util.battery_tint(level, normal or theme.ACCENT)
end

-- Neither ring nor clipboard reports back, so a press shows for a moment. A mount takes seconds and
-- shows until `mounted` or `browse_error` arrives, or 15 s for a daemon that answers neither. The only
-- linked device gets labelled buttons; beside another, each card's actions shrink to icons.
local function device_actions(device, labelled)
    local id = device.id
    local function is(verb)
        local target = id .. ":" .. verb
        return flash:map(function(active) return active == target end)
    end
    local function button(verb, label, glyph_name, on_activate, spinning)
        local slot = "phone-" .. verb .. "-" .. id
        if not labelled then
            return icon_button(glyph_name, on_activate, {
                slot = slot,
                size = theme.control.sm,
                icon_size = theme.icon.sm,
                spinning = spinning,
                selected = is(verb),
            })
        end
        return action_button(label, on_activate, slot,
            { glyph = glyph_name, spinning = spinning, width = "fill", height = theme.control.md })
    end
    -- A switched-off plugin takes its button with it, since the daemon refuses the action.
    local out = {}
    if enabled(device, "findmyphone") then
        out[#out + 1] = button("ring", util.choose(is("ring"), "Ringing", "Ring"), icons.ring, function()
            flash_for(id .. ":ring", 3000)
            android:ring(id)
        end)
    end
    if enabled(device, "clipboard") then
        local sent = is("clipboard")
        out[#out + 1] = button("clipboard", util.choose(sent, "Sent", "Clipboard"),
            util.choose(sent, icons.check, icons.clipboard_send), function()
                flash_for(id .. ":clipboard", 2000)
                android:share_clipboard(id)
            end)
    end
    if enabled(device, "sftp") then
        if device.mounted then
            out[#out + 1] = button("unmount", "Unmount", icons.eject, function() android:unmount(id) end)
        else
            local browsing = is("browse")
            out[#out + 1] = button("browse", util.choose(browsing, "Opening", "Files"), icons.folder_open,
                function()
                    flash_for(id .. ":browse", 15000)
                    android:browse(id)
                end, browsing)
        end
    end
    return out
end

local function device_state(device)
    return device.reconnecting and "Reconnecting to apply the change"
        or device.browse_error and "Files: " .. device.browse_error
        or device.mounted and "Storage mounted"
        or device.charging and "Charging"
        or device.battery and device.battery <= util.battery_thresholds.low and "Battery low"
        or "Connected"
end

local function device_settings(device)
    local id = device.id
    local function current(state)
        return util.find(state.devices, function(candidate) return candidate.id == id end)
    end
    local reconnecting = android:map(function(state)
        local now = current(state)
        return now ~= nil and now.reconnecting
    end)
    local chips = {}
    for _, entry in ipairs(PLUGINS) do
        local on = enabled(device, entry.plugin)
        chips[#chips + 1] = action_button(entry.label, function()
            android:set_plugin_enabled(id, entry.plugin, not on)
        end, "phone-plugin-" .. id .. "-" .. entry.plugin, {
            tone = on and "accent" or "subtle",
            glyph = on and icons.check or entry.icon,
            height = theme.control.xs,
            disabled = reconnecting,
        })
    end
    return column {
        width = "fill",
        spacing = theme.spacing.xs,
        children = {
            section_header("Clipboard"),
            segmented {
                slot = "phone-clipboard-" .. id,
                options = CLIPBOARD_MODES,
                value = android:map(function(state)
                    local now = current(state)
                    return now and clipboard_mode(now) or "Off"
                end),
                on_select = function(mode)
                    local now = current(android:get())
                    if now and enabled(now, "clipboard") ~= (mode ~= "Off") then
                        android:set_plugin_enabled(id, "clipboard", mode ~= "Off")
                    end
                    if mode ~= "Off" then
                        android:set_clipboard_auto_share(id, mode == "Auto")
                    end
                end,
            },
            section_header("Features · a change reconnects"),
            row { width = "fill", wrap = true, spacing = theme.spacing.xs, line_spacing = theme.spacing.xs, children = chips },
            -- Closes the settings, away from the row's chevron where a stray click would land.
            row {
                width = "fill",
                align_h = "end",
                children = { action_button("Unpair", function()
                    settings_for:set("")
                    android:unpair(id)
                end, "phone-unpair-" .. id, { tone = "text_danger", glyph = icons.trash }) },
            },
        },
    }
end

local function linked_card(item)
    local device, id = item.device, item.device.id
    local level = device.battery
    local actions = device.reconnecting and {} or device_actions(device, item.solo)
    local status = {}
    if device.reconnecting then
        status[#status + 1] = spinner(true, theme.icon.sm)
    elseif device.signal_strength then
        status[#status + 1] = glyph(icons.cellular[math.min(device.signal_strength, 4)], theme.DIM, theme.icon.sm,
            { align_v = "center" })
    end
    local line = device_state(device)
    status[#status + 1] = cell(level and not item.solo and string.format("%d%% · %s", level, line) or line,
        device.browse_error and theme.RED or theme.DIM, theme.font.xs, { width = "fill", align_v = "center" })
    local trailing = actions
    if item.solo then
        trailing = level and { cell(util.bold(string.format("%d%%", level)), battery_colour(level, device.charging),
            theme.font.lg, { align_v = "center" }) } or {}
    end
    local children = {
        row {
            width = "fill",
            spacing = theme.spacing.sm,
            align_v = "center",
            children = {
                rect {
                    width = theme.control.md,
                    height = theme.control.md,
                    radius = theme.radius.md,
                    background = theme.ACCENT_SUBTLE,
                    children = { glyph(device_icon(device), theme.ACCENT, theme.icon.md, connection_card.CENTRED) },
                },
                column {
                    width = "fill",
                    spacing = theme.spacing.xs,
                    children = {
                        cell(util.bold(device.name), theme.FG, theme.font.sm, { width = "fill" }),
                        row { width = "fill", spacing = theme.spacing.xs, align_v = "center", children = status },
                    },
                },
                row { spacing = theme.spacing.xs, align_v = "center", children = trailing },
            },
        },
    }
    if level then
        -- The item rebuilds on every change, so the level it carries is current.
        children[#children + 1] = meter(android, function() return level end, battery_colour(level, device.charging))
    end
    if item.solo and #actions > 0 then
        children[#children + 1] = row { width = "fill", spacing = theme.spacing.xs, children = actions }
    end
    local on = #util.filter(PLUGINS, function(entry) return enabled(device, entry.plugin) end)
    children[#children + 1] = panel_row {
        slot = "phone-settings-" .. id,
        icon = icons.tune,
        title = "Sync settings",
        subtitle = not item.open and string.format("Clipboard %s · %d of %d features",
            clipboard_mode(device):lower(), on, #PLUGINS) or nil,
        trailing = glyph(item.open and icons.chevron_down or icons.chevron_right, theme.DIM, theme.icon.sm),
        on_activate = function() settings_for:set(item.open and "" or id) end,
    }
    if item.open then
        children[#children + 1] = device_settings(device)
    end
    return panel_card(children, { tone = "active", spacing = theme.spacing.sm, width = "fill" })
end

local function command_rows(item)
    if item.kind == "command" then
        local command = item.command
        return panel_row {
            icon = icons.command,
            title = command.name,
            subtitle = command.command,
            trailing = panel_action_icon(icons.trash, function()
                android:remove_command(command.id)
            end, { slot = "phone-command-remove-" .. command.id, tint = theme.RED }),
        }
    end
    if item.kind == "add_command" then
        return panel_row {
            slot = "phone-command-add-row",
            icon = icons.plus,
            title = "Add command",
            subtitle = "A button on the phone that runs it here",
            trailing = glyph(item.open and icons.chevron_down or icons.chevron_right, theme.DIM, theme.icon.sm),
            on_activate = function()
                if item.open then
                    close_form()
                else
                    adding:set(true)
                end
            end,
        }
    end
    return column {
        width = "fill",
        spacing = theme.spacing.xs,
        children = {
            input { field = textfield {
                autofocus = true,
                placeholder = "Name on the phone",
                focus_target = name_field,
                on_change = draft_change(command_name),
                on_submit = enter(name_field, line_field),
                on_cancel = close_form,
            } },
            input { field = textfield {
                placeholder = "Command, run with sh -c",
                focus_target = line_field,
                on_change = draft_change(command_line),
                on_submit = enter(line_field, name_field),
                on_cancel = close_form,
            } },
            row {
                width = "fill",
                spacing = theme.spacing.xs,
                children = {
                    action_button("Cancel", close_form, "phone-command-cancel", { tone = "quiet", width = "fill" }),
                    action_button("Add", submit_command, "phone-command-submit", {
                        width = "fill",
                        disabled = computed({ command_name, command_line }, function(name, line)
                            return util.trim(name) == "" or util.trim(line) == ""
                        end),
                    }),
                },
            },
        },
    }
end

local function device_row(item)
    if item.kind == "header" then
        return section_header(item.label)
    end
    if item.device == nil then
        return command_rows(item)
    end
    local device = item.device
    local leading = connection_card.leading(device_icon(device), theme.FG)
    local trailing, subtitle = {}, nil
    if item.kind == "request" then
        subtitle = "Wants to pair"
        trailing[#trailing + 1] = action_button("Accept", function()
            android:accept_pairing(device.id)
        end, "phone-accept-" .. device.id, { height = theme.control.sm })
        trailing[#trailing + 1] = panel_action_icon(icons.close, function()
            android:reject_pairing(device.id)
        end, { slot = "phone-reject-" .. device.id, tint = theme.RED })
    elseif item.kind == "paired" then
        subtitle = "Out of reach"
        trailing[#trailing + 1] = panel_action_icon(icons.trash, function()
            android:unpair(device.id)
        end, { slot = "phone-unpair-" .. device.id, tint = theme.RED })
    elseif device.pairing_sent then
        -- `unpair` withdraws the request; the daemon reports no rejection, so the engine lapses it at 30 s.
        subtitle = "Accept on the device"
        trailing[#trailing + 1] = spinner(true, theme.icon.md)
        trailing[#trailing + 1] = panel_action_icon(icons.close, function()
            android:unpair(device.id)
        end, { slot = "phone-cancel-" .. device.id, tint = theme.RED })
    else
        trailing[#trailing + 1] = action_button("Pair", function()
            android:pair(device.id)
        end, "phone-pair-" .. device.id, { tone = "subtle", height = theme.control.sm })
    end
    return panel_row {
        slot = "phone-device-" .. device.id,
        leading = leading,
        title = device.name,
        subtitle = subtitle,
        opacity = item.kind == "paired" and theme.opacity.muted or nil,
        trailing = row { spacing = theme.spacing.xs, align_v = "center", children = trailing },
    }
end

local no_devices = computed({ rows, cards }, function(out, linked_cards)
    return #linked_cards == 0 and util.find(out, function(item) return item.device ~= nil end) == nil
end)

local body = {
    panel_header {
        title = "Phone",
        icon = android:map(function(state)
            return #linked(state) > 0 and icons.phone_link or icons.phone_link_off
        end, icons.phone_link_off),
        active = android:map(function(state)
            return #linked(state) > 0
        end, false),
        subtitle = util.label(android, state_line),
    },
    list {
        width = "fill",
        spacing = theme.spacing.xs,
        visible = cards:map(function(items) return #items > 0 end),
        items = cards,
        each = linked_card,
        key = function(item) return item.device.id end,
    },
    section_list(rows, "phone_devices", device_row),
    panel_empty_state(
        util.label(android, function(state)
            return state.available and "No devices nearby" or "Start kdeconnect-service to link a phone"
        end),
        no_devices,
        { icon = icons.phone_link_off }
    ),
    -- A broadcast asks every phone in range to answer; no answer looks the same as no phone.
    action_button(flash:map(function(key)
        return key == "search" and "Searching" or "Search again"
    end), function()
        flash_for("search", 3000)
        android:broadcast()
    end, "phone-search", {
        width = "fill",
        spinning = util.is(flash, "search"),
        visible = computed({ android, no_devices }, function(state, none)
            return state.available and none
        end, false),
    }),
}

-- A downward crossing while draining, as `modules/global/power_events.lua` warns for the laptop.
local function crossed(device, was, percent)
    return was ~= nil and was.battery ~= nil and device.battery ~= nil and not device.charging
        and device.battery <= percent and (was.battery > percent or was.charging == true)
end

-- The daemon posts nothing for an incoming request, which lapses in 30 s, so the shell does. `-p`
-- prints the popup's id before the chosen action, so an answer given elsewhere withdraws it.
local popups = {}
android:on_change(function(state, previous)
    local before = {}
    for _, device in ipairs(previous and previous.devices or {}) do
        before[device.id] = device
    end
    local requested = {}
    for _, device in ipairs(state.devices) do
        local was = before[device.id]
        local critical = crossed(device, was, util.battery_thresholds.critical)
        if critical or crossed(device, was, util.battery_thresholds.low) then
            process.detach("notify-send", {
                "-a", "KDE Connect", "-i", "phone", "-u", critical and "critical" or "normal", "-t", "5000", "-e",
                device.name .. (critical and " battery critical" or " battery low"),
                string.format("%d%% left", device.battery),
            })
        end
        if (device.mounted or device.browse_error) and flash:get() == device.id .. ":browse" then
            flash:set("")
        end
        if device.pairing_requested then
            requested[device.id] = true
            if popups[device.id] == nil then
                local id = device.id
                popups[id] = true
                process.run("notify-send", {
                    "-a", "KDE Connect", "-i", "phone", "-e", "-t", "30000", "-p",
                    "-A", "accept=Accept", "-A", "reject=Reject",
                    device.name .. " wants to pair", "Accept only a device you are pairing right now",
                }, function(line)
                    if tonumber(line) then
                        popups[id] = tonumber(line)
                    elseif line == "accept" then
                        android:accept_pairing(id)
                    elseif line == "reject" then
                        android:reject_pairing(id)
                    end
                end, function() end)
            end
        end
    end
    for id, popup in pairs(popups) do
        if not requested[id] then
            popups[id] = nil
            if popup ~= true then
                mantle.notifications:dismiss(popup)
            end
        end
    end
end)

return {
    kind = KIND,
    battery_colour = battery_colour,
    body = body,
    linked = linked,
    -- Exclusive while the add-command form shows: its name field takes keys as it opens.
    keyboard = adding:map(function(typing) return typing and "exclusive" or "none" end),
}

-- The linked phone, what it shares with this PC and what it may run here, through `mantle.android_connect`.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local settings = require("lib.settings")
local ui_state = require("lib.ui_state")
local cell = require("components.cell")
local tile = require("components.tile")
local input = require("components.input")
local toggle = require("components.toggle")
local callout = require("components.callout")
local segmented = require("components.segmented")
local panel_row = require("components.panel_row")
local action_button = require("components.action_button")
local parts = require("modules.global.settings.parts")
local daemon = require("modules.bar.panels.phone_panel")

local PAGE = "phone"
local android = mantle.android_connect

local DEVICE_ICONS = {
    phone = icons.device.phone,
    tablet = icons.device.tablet,
    laptop = icons.device.computer,
    desktop = icons.display,
    tv = icons.television,
}
local SIGNAL = { [0] = "no signal", "weak signal", "fair signal", "good signal", "strong signal" }

-- A daemon that went quiet answers a broadcast.
settings.showing(PAGE):on_change(function(showing)
    if showing then android:broadcast() end
end)

-- ## Phones
local function is_linked(device) return device.paired and (device.reachable or device.reconnecting) end
local devices = android:map(function(state) return util.sorted_by_name(state.devices) end, {})
local linked = devices:map(function(list) return util.filter(list, is_linked) end)
local picked = state("settings_phone", "")
-- The pick among several linked ones, else the first; `false` without any.
local phone = computed({ linked, picked }, function(list, id)
    return util.find(list, function(device) return device.id == id end) or list[1] or false
end, false)
-- Paired but not here, named while no phone is linked.
local away = computed({ devices, phone }, function(list, device)
    local paired = device and {} or util.filter(list, function(item) return item.paired and not is_linked(item) end)
    return util.find(paired, function(item) return item.device_type == "phone" end) or paired[1] or false
end, false)
local any = phone:map(function(device) return device ~= false end)
local settled = phone:map(function(device) return device and not device.reconnecting end)

local function shares(plugin)
    return phone:map(function(device)
        return device ~= false and util.find(device.disabled_plugins, function(off) return off == plugin end) == nil
    end)
end

local function with_phone(run)
    return function(...)
        local device = phone:get()
        if device then run(device, ...) end
    end
end

local stopped = computed({ daemon.starting, daemon.usable }, function(starting, usable)
    return starting and "Starting KDE Connect" or usable and "KDE Connect is not running"
        or "Install kdeconnect-service to link a phone"
end)

-- ## The state in words: `{ title, detail, live }`.
local words = computed({ android, phone, linked, away, stopped }, function(state, device, list, lost, why)
    if not state.available then
        return { "No phone", why, "KDE Connect is off" }
    elseif lost then
        return { lost.name, "Out of reach. Open KDE Connect on it to link again", lost.name .. ", out of reach" }
    elseif not device then
        return { "No phone", "Open KDE Connect on your phone to link", "No phone" }
    end
    local facts = {}
    if device.reconnecting then
        facts[1] = "Reconnecting to apply the change"
    elseif state.transfer_progress then
        facts[1] = string.format("Sending a file, %d%%", state.transfer_progress)
    else
        if device.battery then
            facts[1] = string.format("Battery %d%%%s", device.battery,
                device.charging and " and charging" or "")
        end
        if device.signal_strength then facts[#facts + 1] = SIGNAL[math.min(4, device.signal_strength)] end
    end
    local detail = #facts > 0 and (table.concat(facts, ", "):gsub("^%l", string.upper)) or "Connected"
    local live = #list > 1 and #list .. " phones" or
        device.battery and string.format("%s, %d%%", device.name, device.battery) or device.name
    return { device.name, detail, live }
end, { "No phone", "", "No phone" })

-- ## Verbs
-- The pressed tile while its answer shows. Neither ring nor clipboard reports back; a mount does.
local flash = state("settings_phone_flash", "")
flash:set("")
local flash_timer
local function flash_for(verb, ms)
    if flash_timer then flash_timer:cancel() end
    flash:set(verb)
    flash_timer = timer(ms, function() flash:set("") end)
end
phone:on_change(function(device)
    if flash:get() == "browse" and device and (device.mounted or device.browse_error) then flash:set("") end
end)

local function verb(name, icon, label, busy_label, ms, plugin, run)
    return tile {
        slot = "settings-phone-" .. name,
        icon = icon,
        label = util.choose(util.is(flash, name), busy_label, label),
        disabled = settled:map(function(on) return not on end),
        visible = shares(plugin),
        on_activate = with_phone(function(device)
            flash_for(name, ms)
            run(device.id)
        end),
    }
end
local mounted = phone:map(function(device) return device ~= false and device.mounted end)
local browse = verb("browse", icons.folder_open, "Browse files", "Opening", 15000, "sftp",
    function(id) android:browse(id) end)
browse.visible = computed({ shares("sftp"), mounted }, function(on, up) return on and not up end)
local unmount = verb("unmount", icons.eject, "Close files", "Closing", 3000, "sftp", function(id) android:unmount(id) end)
unmount.visible = mounted

-- ## Shared with this PC
-- A change reconnects the phone, and none is taken until it is back.
local function when_settled(run)
    return with_phone(function(device, value)
        if not device.reconnecting then run(device, value) end
    end)
end
local function dimmed(control)
    control.opacity = util.choose(settled, 1, theme.opacity.disabled)
    return control
end

local function plugin_line(name, plugin, search)
    return parts.line(PAGE, name, dimmed(toggle(shares(plugin), when_settled(function(device, value)
        android:set_plugin_enabled(device.id, plugin, value)
    end), "settings-phone-" .. plugin)), { words = search, inline = any })
end

local clipboard = dimmed(segmented {
    slot = "settings-phone-clipboard",
    options = { "off", "click", "always" },
    labels = { off = "Off", click = "When I click", always = "Always" },
    value = computed({ phone, shares("clipboard") }, function(device, on)
        return not on and "off" or device and device.clipboard_auto_share and "always" or "click"
    end),
    on_select = when_settled(function(device, mode)
        local on = mode ~= "off"
        if shares("clipboard"):get() ~= on then android:set_plugin_enabled(device.id, "clipboard", on) end
        if on then android:set_clipboard_auto_share(device.id, mode == "always") end
    end),
    width = parts.CONTROL,
})

-- ## Other devices
local function other_row(device)
    local id, buttons, sub = device.id, {}, nil
    local function button(label, run, opts)
        buttons[#buttons + 1] = action_button(label, function() run(id) end, "settings-phone-" .. label .. id, opts)
    end
    if device.pairing_requested then
        sub = "Wants to pair"
        button("Decline", function(target) android:reject_pairing(target) end)
        button("Pair", function(target) android:accept_pairing(target) end, { tone = "main" })
    elseif device.paired then
        sub = "Out of reach"
        button("Forget", function(target) android:unpair(target) end, { confirm = "Forget?" })
    elseif device.pairing_sent then
        -- `unpair` withdraws the request.
        sub = "Accept on the device"
        button("Cancel", function(target) android:unpair(target) end)
    else
        button("Pair", function(target) android:pair(target) end)
    end
    return panel_row {
        icon = DEVICE_ICONS[device.device_type] or icons.device.phone,
        title = device.name,
        subtitle = sub,
        trailing = row { spacing = theme.spacing.sm, children = buttons },
    }
end
local requests = devices:map(function(list)
    return util.filter(list, function(device) return device.pairing_requested end)
end)
-- An unpaired device out of reach has nothing to offer.
local others = computed({ devices, away }, function(list, lost)
    return util.filter(list, function(device)
        return not device.pairing_requested and not is_linked(device) and device.id ~= (lost and lost.id) and
            (device.paired or device.reachable)
    end)
end)
local others_name = others:map(function(list)
    return util.find(list, function(device) return device.paired end) and "Other devices" or "Nearby"
end)

-- Whether a section has only the page's title over it, with what else may stand between the two.
local function leads(...)
    return computed({ any, ... }, function(linked_one, ...)
        return not linked_one and util.find({ ... }, function(list) return #list > 0 end) == nil
    end)
end
local function other_devices(id, title, items, first)
    return column {
        id = id,
        width = "fill",
        visible = items:map(function(list) return #list > 0 end),
        children = {
            parts.section(title, { first = first }),
            list { width = "fill", items = items, each = other_row, key = function(device) return device.id end },
        },
    }
end
local requested = other_devices("requests", "Pairing requests", requests, leads())
local nearby = other_devices("nearby", others_name, others, leads(requests))

-- ## Commands
-- The command whose own words show, and the one before it while it folds.
local open_command = state("settings_command_open", "")
local open_before = delay(open_command, theme.motion.resize.duration)

-- One at the page's end unfolds below the cut, so the page follows it.
open_command:on_change(function(id)
    if id == "" then return end
    timer(theme.motion.resize.duration + 50, function()
        local line, page = geometry("settings-command-" .. id .. "-details"):get(), geometry("settings_phone-view"):get()
        local hidden = line.y + line.height + theme.spacing.xl - page.y - page.height
        if hidden > 0 then
            local offset = scroll("settings_phone")
            offset:scroll_to(offset:get() + hidden)
        end
    end)
end)

local function command_row(command)
    local slot = "settings-command-" .. command.id
    local line = cell(command.command, theme.DIM, theme.font.xs, {
        width = "fill", font = theme.mono_font, wrap = "word", max_lines = 6,
    })
    -- Under the name.
    line.margin = { left = theme.icon.lg + theme.spacing.xs + theme.spacing.sm, bottom = theme.spacing.sm }
    return panel_row {
        slot = slot,
        icon = icons.command,
        title = command.name,
        expanded = util.is(open_command, command.id),
        shown = computed({ open_command, open_before }, function(now, before)
            return now == command.id or before == command.id
        end),
        on_activate = function() open_command:set(open_command:get() == command.id and "" or command.id) end,
        details = line,
        aside = action_button(nil, function() android:remove_command(command.id) end, slot .. "-remove",
            { size = "small", tone = "text", glyph = icons.trash, confirm = "Delete?" }),
    }
end

local commands = android:map(function(state) return util.chunk(util.sorted_by_name(state.commands), 2) end, {})

local name_draft, line_draft = state("settings_command_name", ""), state("settings_command_line", "")
local name_field, line_field = focus_target("settings-command-name"), focus_target("settings-command-line")
local incomplete = computed({ name_draft, line_draft }, function(name, command)
    return util.trim(name) == "" or util.trim(command) == ""
end)
local function clear()
    name_field:set_text("")
    line_field:set_text("")
    name_draft:set("")
    line_draft:set("")
end
ui_state.on_modal_close(settings.KIND, function()
    clear()
    open_command:set("")
end)

local function add()
    if incomplete:get() then return false end
    android:add_command(util.trim(name_draft:get()), util.trim(line_draft:get()))
    clear()
    return true
end

-- Enter empties its field and then reports "", so a form not ready to send gets its text back, that one report
-- is skipped, and typing moves to the other field.
local restored = false
local function draft_field(target, draft, other, slot, placeholder, width)
    local box = input { slot = slot, field = textfield {
        placeholder = placeholder,
        accessible_name = placeholder,
        focus_target = target,
        escape = "blur",
        on_change = function(text)
            if restored then restored = false else draft:set(text) end
        end,
        on_submit = function(text)
            if not add() then
                restored = text ~= ""
                target:set_text(text)
                if util.trim(text) ~= "" then other:request() end
            end
        end,
        on_cancel = function() focus_target("settings_search"):request() end,
    } }
    box.width = width
    return box
end

local command_form = row {
    width = "fill",
    margin = { top = theme.spacing.md },
    spacing = theme.spacing.sm,
    children = {
        draft_field(name_field, name_draft, line_field, "settings-command-name", "Name on the phone", theme.settings_sidebar_width * 0.85 // 1),
        draft_field(line_field, line_draft, name_field, "settings-command-line", "Command", "fill"),
        action_button("Add", add, "settings-command-add", { height = theme.control.lg, disabled = incomplete }),
    },
}

local available = android:map(function(state) return state.available end, false)
settings.add(PAGE, "Phone commands", "run commands")
local commands_section = parts.lit("Phone commands", column {
    id = "commands",
    width = "fill",
    radius = theme.radius.md,
    visible = available,
    children = {
        parts.section("Commands the phone can run here", { first = leads(requests, others) }),
        list {
            width = "fill",
            items = commands,
            key = function(two)
                return table.concat(
                    util.map(two, function(command) return command.id .. command.name end), "|")
            end,
            each = function(two)
                local first = command_row(two[1])
                return two[2] and parts.pair(first, command_row(two[2])) or first
            end,
        },
        command_form,
    },
})

return {
    live = words:map(function(held) return held[3] end),
    node = parts.page(PAGE, {
        title = words:map(function(held) return held[1] end),
        detail = words:map(function(held) return held[2] end),
        action = row { spacing = theme.spacing.sm, children = {
            action_button("Start", daemon.start, "settings-phone-start", {
                tone = "main",
                visible = computed({ available, daemon.usable, daemon.starting }, function(up, usable, starting)
                    return usable and not up and not starting
                end),
            }),
            action_button("Search again", function() android:broadcast() end, "settings-phone-search",
                { visible = computed({ any, available }, function(on, up) return up and not on end) }),
            action_button("Forget", function()
                local device = phone:get() or away:get()
                if device then android:unpair(device.id) end
            end, "settings-phone-forget", {
                confirm = "Forget?", visible = computed({ any, away }, function(on, lost) return on or lost ~= false end),
            }),
        } },
    }, {
        rect {
            width = "fill",
            margin = { bottom = theme.spacing.lg },
            visible = linked:map(function(list) return #list > 1 end),
            children = { segmented {
                slot = "settings-phone-pick",
                options = linked:map(function(list) return util.map(list, function(device) return device.id end) end),
                value = phone:map(function(device) return device and device.id or "" end),
                format = function(id)
                    local device = util.find(linked:get(), function(item) return item.id == id end)
                    return device and device.name or ""
                end,
                on_select = function(id) picked:set(id) end,
            } },
        },
        callout(
            phone:map(function(device)
                return device and device.browse_error and
                    "Couldn't open its files: " .. device.browse_error or ""
            end),
            { bottom = theme.spacing.md }),
        column { width = "fill", visible = any, children = {
            row { width = "fill", spacing = theme.spacing.sm, children = {
                verb("ring", icons.ring, "Ring", "Ringing", 3000, "findmyphone", function(id) android:ring(id) end),
                verb("clipboard", icons.clipboard_send, "Send clipboard", "Sent", 2000, "clipboard", function(id)
                    android
                        :share_clipboard(id)
                end),
                browse,
                unmount,
            } },
            parts.section("Shared with this PC", { trailing = "A change reconnects the phone" }),
            parts.line(PAGE, "Clipboard", clipboard, { words = "copy, send clipboard", inline = any }),
            parts.pair(plugin_line("Notifications", "notification", "phone notifications"),
                plugin_line("Control music from the phone", "mpris", "media")),
            parts.pair(plugin_line("Mute sound during calls", "telephony", "calls"),
                plugin_line("Let this PC ring the phone", "findmyphone", "find my phone")),
            parts.pair(plugin_line("Browse phone files", "sftp", "files"),
                plugin_line("Receive files from phone", "share", "share")),
        } },
        requested,
        -- Devices to pair come first until one is linked.
        column { width = "fill", children = any:map(function(on)
            return on and { commands_section, nearby } or { nearby, commands_section }
        end) },
    }),
}

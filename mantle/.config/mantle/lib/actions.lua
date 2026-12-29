-- What the launcher can do besides opening apps: each action's name, the words people look for it by, how it
-- stands now, and what runs it. No nodes.
local icons = require("config.icons")
local util = require("lib.util")
local store = require("lib.store")
local ui_state = require("lib.ui_state")
local compositor = require("lib.compositor")
local audio = require("lib.audio")
local idle = require("lib.idle")
local asusd = require("lib.asusd")
local updates = require("lib.updates")
local recorder = require("lib.screen_recording")
local notifications = require("lib.notifications")
local notification_state = require("lib.notification_state")
local wallpaper = require("lib.wallpaper")
local colour_choice = require("lib.colour_choice")

---@class Action
---@field id string
---@field name string
---@field words string Comma-separated words that also find it.
---@field group string The heading on the Actions tab, or `""` for one only a search shows.
---@field kind? "action"|"panel"|"page" What it is called in a list of results. Default "action".
---@field icon? string A `config/icons.lua` glyph.
---@field capture? string[] `components/capture_icon.lua`'s frame and content, in place of `icon`.
---@field on? Signal<boolean> An On/Off pill, which `toggle` flips.
---@field toggle? fun()
---@field value? Signal<string> How it stands, in words.
---@field swatch? Signal<Color> How it stands, as a colour.
---@field visible? Signal<boolean>|boolean Hides what this machine or moment cannot do.
---@field danger? string Runs only after a countdown that reads "<danger> in 10".
---@field careful? boolean Leads a search only by its own name.
---@field after_close? boolean Runs once the launcher is off the screen, for what would picture it or needs the keyboard.
---@field verb? string|fun(): string What Enter does. Default its name.
---@field run fun(query: string): string?, table? What happened, to say while the launcher stays open, and the wallpapers to go back to. Without words the launcher closes.

local M = {}

local function detach(command, ...)
    process.detach(command, { ... })
end

-- What a restart would cut short: "4 of 24", or `false`.
local power = {
    lock = function() mantle.lock:lock() end,
    sleep = function() detach("systemctl", "suspend") end,
    log_out = compositor.logout,
    restart = function() detach("systemctl", "reboot") end,
    power_off = function() detach("systemctl", "poweroff") end,
    blocked_by_update = computed({ updates.phase, updates.progress }, function(phase, progress)
        return phase == "running" and progress.count
    end, false),
}
M.blocked_by_update = power.blocked_by_update

-- Each panel by the name a person gives it: its `kind`, and the bar button it hangs from.
local PANELS = {
    network = { "network", "network" },
    bluetooth = { "bluetooth", "bluetooth" },
    sound = { "audio", "volume" },
    battery = { "battery", "battery" },
    clock = { "notifications", "clock" },
    music = { "media", "media_indicator" },
    phone = { "phone", "phone" },
    updates = { updates.KIND, updates.KIND },
    recording = { "screen_recorder", "screen_recorder" },
}

local function open_panel(name)
    local kind, slot = table.unpack(PANELS[name])
    local rect = hover_rect(slot):get()
    local focused = util.focused_output(mantle.workspaces:get())
    if rect.width <= 1 then
        -- Its button was never pointed at, so nothing says where it is: near the end most of them sit at.
        local screens = mantle.screens:get()
        local screen = util.find(screens, function(item) return item.name == focused end) or screens[1]
        rect = { x = (screen and screen.width or 1920) * 0.85, y = 0, width = 1, height = 1 }
    end
    -- Where the search was typed, not where the pointer last met a bar.
    ui_state.pointer_output:set(focused)
    ui_state.open_panel(kind, rect)
end

-- Where each settings page is until one window holds them all.
local PAGES = {
    appearance = function() ui_state.active_modal:set("appearance") end,
    sleep = function() ui_state.active_modal:set("idle_settings") end,
    updates = function() open_panel("updates") end,
    recording = function() open_panel("recording") end,
    phone = function() open_panel("phone") end,
}

---Opens a settings page, or the first of them.
---@param page? "appearance"|"screens"|"sleep"|"updates"|"recording"|"phone"
function M.open_settings(page)
    PAGES[page or "appearance"]()
end

local function sink() return audio.default_sink(mantle.audio:get()) end
local function source() return audio.active_device((mantle.audio:get() or {}).sources) end
local function muted(side)
    return mantle.audio:map(function(state)
        local device = audio.active_device(state[side])
        return device ~= nil and device.muted
    end, false)
end
local function toggle_mute(device)
    if device then
        mantle.audio:toggle_mute(device.id)
    end
end
local sound_muted, mic_muted = muted("sinks"), muted("sources")

local DND = { off = "Off", sharing = "While sharing", on = "On" }
local NEXT_DND = { off = "sharing", sharing = "on", on = "off" }
local dnd = computed({ mantle.notifications, store.notifications_dnd_while_sharing }, function(payload, sharing)
    return payload.dnd and "on" or sharing and "sharing" or "off"
end, "sharing")

local waiting = mantle.updates:map(function(state) return #state.packages end, 0)
local inbox = mantle.notifications:map(function(payload) return #notifications.history(payload) end, 0)

-- asusd's profiles on an ASUS laptop, else power-profiles-daemon's.
local power_mode = computed({ asusd.state, mantle.power }, function(asus, state)
    return {
        now = asus and asus.profile or state.active_profile,
        all = asus and asus.profiles or state.profiles or {},
        on_battery = state.on_battery == true,
    }
end, { all = {} })
local function mode_name(name) return name and util.humanize(name) or "" end
local function following(items, now)
    for index, item in ipairs(items) do
        if item == now then return items[index % #items + 1] end
    end
    return items[1]
end

local recording = recorder.recording
local idle_recorder = recording:map(function(up) return not up end)
-- hdrshot takes a region or a screen; only niri takes a window.
local on_niri = mantle.workspaces:map(function(workspaces) return workspaces.compositor == "niri" end, false)
local function screenshot(niri, hyprland)
    return function()
        if on_niri:get() then
            detach("niri", "msg", "action", niri)
        else
            detach("hdrshot", hyprland)
        end
    end
end

-- The phone the bar shows, for a verb its settings may have switched off.
local function with_phone(plugin, words, run)
    return function()
        local devices = util.filter((mantle.android_connect:get() or {}).devices, function(device)
            return device.paired and device.reachable
        end)
        local phone = util.sorted_by_name(devices)[1]
        if not phone then
            return "No phone is linked"
        elseif util.find(phone.disabled_plugins, function(off) return off == plugin end) then
            return "That is switched off in the phone's settings"
        end
        run(phone.id)
        return words and string.format(words, phone.name)
    end
end
local phones = mantle.android_connect:map(function(state) return state.available end, false)

local function panel(id, name, icon, words, visible, open)
    return {
        id = id,
        name = name,
        icon = icon,
        words = words,
        group = "",
        kind = "panel",
        visible = visible,
        run = open or function() open_panel(id) end,
    }
end

-- Another view of the clock's panel, set after the open, which folds everything.
local function clock_view(set)
    return function()
        open_panel("clock")
        set()
    end
end

local function page(id, name, icon, words)
    return {
        id = "settings-" .. id,
        name = name,
        icon = icon,
        words = words,
        group = "Settings",
        kind = "page",
        visible = PAGES[id] and true or false,
        verb = "Open settings",
        run = function() M.open_settings(id) end,
    }
end

---@type Action[]
local list = {
    { id = "lock",    name = "Lock",    icon = icons.lock,    group = "Power", words = "lock screen",               run = power.lock },
    { id = "sleep",   name = "Sleep",   icon = icons.idle,    group = "Power", words = "suspend, sleep",            careful = true,  run = power.sleep },
    { id = "log-out", name = "Log out", icon = icons.logout,  group = "Power", words = "log out, logout, sign out", careful = true,  danger = "Logging out", run = power.log_out },
    { id = "restart", name = "Restart", icon = icons.restart, group = "Power", words = "restart, reboot",           careful = true,  danger = "Restarting",  run = power.restart },
    {
        id = "power-off",
        name = "Power off",
        icon = icons.power,
        group = "Power",
        words = "power off, poweroff, shut down, shutdown, turn off, off",
        careful = true,
        danger = "Powering off",
        run = power.power_off,
    },

    {
        id = "wifi",
        name = "Wi-Fi",
        icon = icons.wifi[4],
        group = "Quick switches",
        kind = "panel",
        words = "network, wireless, internet, dns, ip address, wifi password, wi-fi password, password, vpn",
        visible = mantle.network:map(function(state) return state.wifi_present end, false),
        on = mantle.network:map(function(state) return state.wifi_enabled end, false),
        toggle = function()
            local state = mantle.network:get()
            if state then mantle.network:set_wifi_enabled(not state.wifi_enabled) end
        end,
        run = function() open_panel("network") end,
    },
    {
        id = "bluetooth",
        name = "Bluetooth",
        icon = icons.bt_on,
        group = "Quick switches",
        kind = "panel",
        words = "pair, wireless headphones, earbuds",
        visible = mantle.bluetooth:map(function(state) return state.available end, false),
        on = mantle.bluetooth:map(function(state) return state.enabled end, false),
        toggle = function()
            local state = mantle.bluetooth:get()
            if state then mantle.bluetooth:set_enabled(not state.enabled) end
        end,
        run = function() open_panel("bluetooth") end,
    },
    {
        id = "dnd",
        name = "Do Not Disturb",
        icon = icons.bell_off,
        group = "Quick switches",
        words = "dnd, quiet, silence",
        value = dnd:map(function(mode) return DND[mode] end),
        verb = function() return "Change to " .. DND[NEXT_DND[dnd:get()]] end,
        run = function()
            local mode = NEXT_DND[dnd:get()]
            mantle.notifications:set_dnd(mode == "on")
            -- "On" keeps the sharing rule for when it is turned off again.
            if mode ~= "on" then
                store:set("notifications_dnd_while_sharing", mode == "sharing")
            end
            return "Do Not Disturb: " .. DND[mode]
        end,
    },
    {
        id = "awake",
        name = "Always keep awake",
        icon = icons.awake,
        group = "Quick switches",
        words = "keep awake, stay awake, caffeine",
        on = idle.manual,
        toggle = function() idle.manual:set(not idle.manual:get()) end,
        verb = function() return idle.manual:get() and "Turn off" or "Turn on" end,
        run = function()
            idle.manual:set(not idle.manual:get())
            return idle.manual:get() and "Always awake" or "This PC can sleep again"
        end,
    },
    {
        id = "mute",
        name = "Mute sound",
        icon = icons.vol_muted,
        group = "Quick switches",
        words = "mute, unmute, silent",
        on = sound_muted,
        toggle = function() toggle_mute(sink()) end,
        verb = function() return sound_muted:get() and "Unmute sound" or "Mute sound" end,
        run = function()
            toggle_mute(sink())
            return sound_muted:get() and "Sound on" or "Sound muted"
        end,
    },
    {
        id = "mute-mic",
        name = "Mute microphone",
        icon = icons.mic_muted,
        group = "Quick switches",
        words = "mute, unmute",
        on = mic_muted,
        toggle = function() toggle_mute(source()) end,
        verb = function() return mic_muted:get() and "Unmute microphone" or "Mute microphone" end,
        run = function()
            toggle_mute(source())
            return mic_muted:get() and "Microphone on" or "Microphone muted"
        end,
    },

    {
        id = "screenshot",
        name = "Take a screenshot",
        capture = { "screen", "picture" },
        group = "Screen",
        words = "screenshot, capture, print screen, whole screen",
        after_close = true,
        run = screenshot("screenshot-screen", "output"),
    },
    {
        id = "screenshot-region",
        name = "Screenshot a region",
        capture = { "region", "picture" },
        group = "Screen",
        words = "screenshot, capture, snip",
        after_close = true,
        run = screenshot("screenshot", "region"),
    },
    {
        id = "screenshot-window",
        name = "Screenshot a window",
        capture = { "window", "picture" },
        group = "Screen",
        words = "screenshot, capture",
        visible = on_niri,
        after_close = true,
        run = screenshot("screenshot-window"),
    },
    {
        id = "record-region",
        name = "Record a region",
        capture = { "region", "ring" },
        group = "Screen",
        words = "screen recorder, capture",
        visible = idle_recorder,
        after_close = true,
        run = function() recorder.start("selection") end,
    },
    {
        id = "record-screen",
        name = "Record the screen",
        capture = { "screen", "ring" },
        group = "Screen",
        words = "screen recorder, capture",
        visible = idle_recorder,
        after_close = true,
        run = function() recorder.start() end,
    },
    {
        id = "stop-recording",
        name = "Stop and save recording",
        icon = icons.stop,
        group = "Screen",
        words = "stop recording, record, recording, finish",
        visible = recording,
        run = recorder.stop,
    },
    {
        id = "brightness",
        name = "Brightness",
        icon = icons.brightness,
        group = "Screen",
        words = "dim, brighter, backlight",
        -- A machine without a backlight never pushes one.
        visible = mantle.brightness:map(function() return true end, false),
        value = mantle.brightness:map(function(state) return state.percent .. "%" end, ""),
        verb = function()
            local state = mantle.brightness:get()
            return "Change to " .. (state and state.percent // 10 % 10 * 10 + 10 or 100) .. "%"
        end,
        run = function()
            local state = mantle.brightness:get()
            local percent = state and state.percent // 10 % 10 * 10 + 10 or 100
            mantle.brightness:set(percent)
            return "Brightness " .. percent .. "%"
        end,
    },

    {
        id = "updates",
        name = "Check for updates",
        icon = icons.updates,
        group = "System",
        words = "update, updates, upgrade",
        visible = mantle.updates:map(function(state) return state.package_manager ~= nil end, false),
        value = computed({ updates.phase, waiting, mantle.updates }, function(phase, count, state)
            return phase == "running" and "Updating" or state.checking and "Checking"
                or count > 0 and count .. " waiting" or "Up to date"
        end, ""),
        run = function()
            if updates.phase:get() ~= "running" then
                mantle.updates:check()
            end
            open_panel("updates")
        end,
    },
    {
        id = "power-mode",
        name = "Power mode",
        icon = icons.tune,
        group = "System",
        words = "performance, quiet, balanced, power saver",
        visible = power_mode:map(function(mode) return #mode.all > 1 end),
        value = power_mode:map(function(mode) return mode_name(mode.now) end),
        verb = function()
            local mode = power_mode:get()
            return "Change to " .. mode_name(following(mode.all, mode.now))
        end,
        run = function()
            local mode = power_mode:get()
            local name = following(mode.all, mode.now)
            if asusd.state:get() then
                asusd.set_profile(name, mode.on_battery)
            else
                mantle.power:set_profile(name)
            end
            return "Power mode: " .. mode_name(name)
        end,
    },
    {
        id = "layout",
        name = "Change keyboard layout",
        icon = icons.keyboard,
        group = "System",
        words = "language, arabic, english, keyboard",
        visible = mantle.keyboard:map(function(state) return state.layout_count >= 2 end, false),
        value = mantle.keyboard:map(function(state) return state.active_layout end, ""),
        run = function()
            local state = mantle.keyboard:get()
            if state and state.layout_count >= 2 then
                mantle.keyboard:switch_layout((state.active_layout_index + 1) % state.layout_count)
            end
            return "Keyboard layout changed"
        end,
    },
    {
        id = "clear-notifications",
        name = "Clear notifications",
        icon = icons.bell_active,
        group = "System",
        words = "dismiss",
        value = inbox:map(function(count) return count > 0 and tostring(count) or "None" end),
        run = function()
            notifications.dismiss(notifications.history(mantle.notifications:get()))
            return "Notifications cleared"
        end,
    },

    {
        id = "random-wallpaper",
        name = "Random wallpaper",
        icon = icons.shuffle,
        group = "Look",
        words = "shuffle, background, picture",
        run = function()
            local before = store.wallpapers:get()
            wallpaper.randomize_all()
            return "A new wallpaper is on your desktop", before
        end,
    },
    {
        id = "accent",
        name = "Change accent",
        icon = icons.palette,
        group = "Look",
        words = "accent colour, theme accent",
        swatch = colour_choice.seed:map(function(seed) return seed ~= "" and seed or "#00000000" end),
        run = function()
            colour_choice.set_accent(following(colour_choice.candidates:get(), colour_choice.seed:get()))
            return "Accent changed"
        end,
    },

    {
        id = "ring",
        name = "Ring my phone",
        icon = icons.ring,
        group = "Phone",
        words = "find my phone, lost phone",
        visible = phones,
        run = with_phone("findmyphone", "%s is ringing", function(id) mantle.android_connect:ring(id) end),
    },
    {
        id = "send-clipboard",
        name = "Send clipboard",
        icon = icons.clipboard_send,
        group = "Phone",
        words = "phone, copy",
        visible = phones,
        run = with_phone("clipboard", "Sent to %s", function(id) mantle.android_connect:share_clipboard(id) end),
    },
    {
        id = "browse-files",
        name = "Browse files",
        icon = icons.folder_open,
        group = "Phone",
        words = "phone files",
        visible = phones,
        run = with_phone("sftp", nil, function(id) mantle.android_connect:browse(id) end),
    },

    page("appearance", "Appearance", icons.wallpaper,
        "theme settings, colours, look, style, theme, dark mode, light mode, accent, contrast, transition, picture fit, catppuccin, gruvbox, tokyo night, dracula"),
    page("screens", "Screens", icons.display,
        "display, monitor, resolution, second screen, external, refresh rate, scale"),
    page("sleep", "Sleep and power", icons.awake, "power, idle, lock, sleep, timeout, screen timeout, timer, sleep timer"),
    page("updates", "Updates", icons.updates, "update, upgrade, packages, aur, developer tools"),
    page("recording", "Recording", icons.record_start, "record, capture, video, quality, frame rate"),
    page("phone", "Phone", icons.phone_link, "kde connect, android"),

    panel("sound", "Sound", icons.vol_high,
        "volume, audio, speakers, microphone, mic, output, outputs, headphones, headphone"),
    panel("battery", "Battery", icons.battery_levels[5], "charge, battery health",
        mantle.battery:map(function(state) return state.present end, false)),
    panel("clock", "Notifications", icons.bell_active, "alerts"),
    panel("music", "Music", icons.music_note, "media, song, play, pause",
        mantle.mpris:map(function(state) return #state.players > 0 end, false)),
    panel("phone", "Phone", icons.phone_link, "kde connect", phones),
    panel("weather", "Weather", icons.weather_cloud, "forecast, tomorrow, rain, temperature, sun, wind", nil,
        clock_view(function() notification_state.forecast.expanded:set(true) end)),
    panel("calendar", "Calendar", icons.calendar, "clock, date, month, day", nil, clock_view(function() end)),
}

M.list = list
local gates = {}
for _, action in ipairs(list) do
    action.kind = action.kind or "action"
    if type(action.visible) == "userdata" then
        gates[#gates + 1] = action.visible
    end
end

-- What can run now, in order.
M.available = computed(gates, function(...)
    local open, at = { ... }, 0
    return util.filter(list, function(action)
        if type(action.visible) ~= "userdata" then
            return action.visible ~= false
        end
        at = at + 1
        return open[at]
    end)
end)

-- "4 of 24" as the reason to wait, or nothing where the count is not known yet.
function M.update_warning(count)
    return (count or "") ~= "" and "Updating, " .. count or "An update is running"
end

return M

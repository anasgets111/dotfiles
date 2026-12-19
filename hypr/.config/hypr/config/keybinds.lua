local mod = "SUPER"
local file_manager = "uwsm app -- nautilus"
local browser = "uwsm app -- zen-browser"
local menu = "mantle toggle modal launcher"
local lock_command = "loginctl lock-session"
local layout_keys = { "ALT + SHIFT_L", "ALT + SHIFT_R", "SHIFT + ALT_L", "SHIFT + ALT_R" }

local function bind(keys, dispatcher, options)
    if type(keys) == "string" then keys = { keys } end

    for _, key in ipairs(keys) do
        hl.bind(key, dispatcher, options)
    end
end

local workspace_keys = {
    { "1", "KP_End" },
    { "2", "KP_Down" },
    { "3", "KP_Next" },
    { "4", "KP_Left" },
    { "5", "KP_Begin" },
    { "6", "KP_Right" },
    { "7", "KP_Home" },
    { "8", "KP_Up" },
    { "9", "KP_Prior" },
    { "0", "KP_Insert" },
}

for workspace, keys in ipairs(workspace_keys) do
    for _, key in ipairs(keys) do
        bind(mod .. " + " .. key, hl.dsp.focus({ workspace = workspace }))
        bind(mod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = workspace }))
    end
end

local directions = {
    { key = "left",  direction = "l", x = -15, y = 0,   description = "to the left" },
    { key = "right", direction = "r", x = 15,  y = 0,   description = "to the right" },
    { key = "up",    direction = "u", x = 0,   y = -15, description = "upwards" },
    { key = "down",  direction = "d", x = 0,   y = 15,  description = "downwards" },
}

for _, direction in ipairs(directions) do
    bind(mod .. " + " .. direction.key, hl.dsp.focus({ direction = direction.direction }),
        { description = "Move focus " .. direction.description })
    bind(mod .. " + SHIFT + " .. direction.key, hl.dsp.window.move({ direction = direction.direction }),
        { description = "Move window " .. direction.description })
    bind(mod .. " + CTRL + SHIFT + " .. direction.key,
        hl.dsp.window.resize({ x = direction.x, y = direction.y, relative = true }),
        { description = "Resize " .. direction.description })
end

local keybinds = {
    -- Window management
    { mod .. " + Q",                                     hl.dsp.window.close() },
    { mod .. " + V",                                     hl.dsp.window.float({ action = "toggle" }) },
    { mod .. " + F",                                     hl.dsp.window.fullscreen({ action = "toggle" }) },
    { mod .. " + J",                                     hl.dsp.layout("togglesplit") },
    { mod .. " + mouse:272",                             hl.dsp.window.drag(),                                           { mouse = true } },
    { mod .. " + mouse:273",                             hl.dsp.window.resize(),                                         { mouse = true } },

    -- Special workspaces
    { { mod .. " + Return", mod .. " + KP_Enter" },      hl.dsp.workspace.toggle_special("terminal") },
    { mod .. " + SHIFT + S",                             hl.dsp.window.move({ workspace = "special:terminal" }) },
    { mod .. " + D",                                     hl.dsp.workspace.toggle_special("vesktop") },
    { mod .. " + T",                                     hl.dsp.workspace.toggle_special("telegram") },

    -- Cycle workspaces
    { { mod .. " + Tab", mod .. " + mouse_down" },       hl.dsp.focus({ workspace = "e+1" }) },
    { { mod .. " + SHIFT + Tab", mod .. " + mouse_up" }, hl.dsp.focus({ workspace = "e-1" }) },

    -- Apps and utilities
    { mod .. " + E",                                     hl.dsp.exec_cmd(file_manager) },
    { mod .. " + B",                                     hl.dsp.exec_cmd(browser) },
    { "CTRL + ALT + Delete",                             hl.dsp.exec_cmd("uwsm app -- missioncenter") },
    { mod .. " + space",                                 hl.dsp.exec_cmd(menu) },
    { mod .. " + SHIFT + W",                             hl.dsp.exec_cmd("mantle toggle modal wallpaper_picker") },
    { mod .. " + CTRL + P",                              hl.dsp.exec_cmd("mantle toggle modal idle_settings") },
    { mod .. " + C",                                     hl.dsp.exec_cmd("uwsm app -- t3code") },
    { mod .. " + Z",                                     hl.dsp.exec_cmd("uwsm app -- zeditor") },
    { mod .. " + H",                                     hl.dsp.exec_cmd("uwsm app -- heroic", { workspace = "6" }) },
    { mod .. " + G",                                     hl.dsp.exec_cmd("uwsm app -- steam", { workspace = "6" }) },
    { mod .. " + n",                                     hl.dsp.exec_cmd("say --clipboard") },
    { mod .. " + CTRL + S",                              hl.dsp.exec_cmd("hex dictation toggle") },
    -- Hold to dictate: Hex's own shortcuts need the GlobalShortcuts portal, which fails to bind here.
    { "Scroll_Lock",                                     hl.dsp.exec_cmd("hex dictation start") },
    { "Scroll_Lock",                                     hl.dsp.exec_cmd("hex dictation stop"),                          { release = true } },
    { mod .. " + M",                                     hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle") },
    -- Layout on Alt+Shift release, in either order; any other key in between cancels it, so app shortcuts keep Alt+Shift.
    { layout_keys,                                       hl.dsp.exec_cmd("hyprctl switchxkblayout all next"),            { release = true } },

    -- System and lock
    { mod .. " + L",                                     hl.dsp.exec_cmd(lock_command) },
    { mod .. " + SHIFT + L",                             hl.dsp.exec_cmd("uwsm stop") },
    { "switch:on:Lid Switch",                            hl.dsp.exec_cmd(lock_command),                                  { locked = true } },

    -- Media and hardware
    { "XF86AudioRaiseVolume", hl.dsp.exec_cmd(
        "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%+ && wpctl set-mute @DEFAULT_AUDIO_SINK@ 0"),
        { locked = true, repeating = true } },
    { "XF86AudioLowerVolume", hl.dsp.exec_cmd(
        "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%- && wpctl set-mute @DEFAULT_AUDIO_SINK@ 0"),
        { locked = true, repeating = true } },
    { "XF86MonBrightnessUp", hl.dsp.exec_cmd("brightnessctl -q set 5%+"),
        { locked = true, repeating = true } },
    { "XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl -q set 5%-"),
        { locked = true, repeating = true } },
    { "XF86AudioMute",                       hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),   { locked = true } },
    { "XF86AudioMicMute",                    hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), { locked = true } },
    { "XF86AudioNext",                       hl.dsp.exec_cmd("mantle call media.control next"),               { locked = true } },
    { { "XF86AudioPause", "XF86AudioPlay" }, hl.dsp.exec_cmd("mantle call media.control play_pause"),         { locked = true } },
    { "XF86AudioPrev",                       hl.dsp.exec_cmd("mantle call media.control previous"),           { locked = true } },
    { "XF86Calculator",                      hl.dsp.exec_cmd("uwsm app -- gnome-calculator"),                 { locked = true } },

    -- Screenshots
    { "Print",                               hl.dsp.exec_cmd("hdrshot region") },
    { "CTRL + Print",                        hl.dsp.exec_cmd("hdrshot output") },
    { "SHIFT + Print",                       hl.dsp.exec_cmd("mantle call rec.toggle") },
}

for _, binding in ipairs(keybinds) do
    bind(table.unpack(binding))
end

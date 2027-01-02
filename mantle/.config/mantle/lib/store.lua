-- Restart-persistent config in one file. This file sets the path; the engine has no default.
-- Only runtime user changes live here; `config/` hot-reloads through `require`.
local state_home = os.getenv("XDG_STATE_HOME")
if not state_home or state_home == "" then
    state_home = (os.getenv("HOME") or "") .. "/.local/state"
end

-- `defaults` fills missing keys and creates the file on first run; existing values are kept.
return persistent_table {
    path = state_home .. "/mantle/state.json",
    defaults = {
        -- One entry per output, `{ path = ..., fit = ... }`.
        wallpapers = {},
        -- `<name>` of a `wallpaper_<name>.frag` in `wallpaper.SHADER_FOLDER`, or `"fade"` for the built-in.
        wallpaper_transition = "fade",
        -- `"dark"` or `"light"`; `lib/app_colours.lua` pushes it to the portal and every app config.
        colour_scheme = "dark",
        -- `palette.scheme` variant: "tonal_spot" (calm), "content" (matches the wallpaper) or "vibrant".
        colour_style = "content",
        -- `palette.scheme` contrast for the wallpaper's colours: 0, 0.5 or 1.
        colour_contrast = 0,
        -- Wallpaper path to the candidate seed chosen as its accent; absent means Score's best.
        colour_accents = {},
        -- `"wallpaper"`, or a `config/colour_presets.lua` name to use that scheme instead.
        colour_source = "wallpaper",
        -- Preset name to its chosen accent name; absent means the preset's own.
        colour_preset_accents = {},
        -- Cached whole so a restart inside the hour draws before any request. `weather_location`
        -- carries the `timezone` it was resolved from, telling "same place" from "moved"; write it by
        -- hand to pin a place and skip lookups.
        weather_code = -1,
        weather_temperature = 0,
        weather_daily = {},
        weather_hourly = {},
        weather_air = {},
        weather_updated_at = 0,
        weather_location = {},
        -- Rates keyed by lowercase code; a restart inside the day reuses them.
        currency_rates = {},
        currency_updated_at = 0,
        -- Launcher launches by desktop id, `{ count = n, last = os.time() }`.
        app_usage = {},
        -- The list travels with the check time: a restart inside the interval skips its check, and
        -- without the list it would say "up to date" for the rest of the hour.
        updates_checked_at = 0,
        updates_packages = {},
        updates_notified = "",
        -- `install_finished_at` of the last install whose result was shown.
        updates_announced = 0,
        -- Keyed by `config/dev_tools.lua` name. Absent means on; only an explicit `false` holds one back.
        updates_dev_tools = {},
        updates_aur = true,
        screen_recorder = { audio = "desktop", quality = "high", fps = 60, container = "mp4" },
        -- Popups and sounds pause while an app captures the screen, so a chat never lands in a stream.
        notifications_dnd_while_sharing = true,
        -- Your own Do Not Disturb, never the sharing rule's quiet.
        notifications_dnd = false,
        -- What the history held, for the next start (`lib/notification_state.lua`).
        notifications_kept = {},
        -- Two profiles keyed by mains state. `lib/idle.lua` holds every default.
        idle = {},
        -- The screen's level on each power source, as it was left there; these are the first ones.
        brightness_plugged = 100,
        brightness_battery = 50,
        -- The source they were last switched for, `"plugged"` or `"battery"`.
        brightness_source = "",
        -- The radios that were off already when airplane mode came on (`lib/airplane.lua`).
        airplane_kept_off = {},
        -- 24-hour times everywhere, the login screen included (`lib/login_theme.lua`).
        clock_24h = false,
        -- The bar's media visualizer: `"wave"` or `"bars"`, chosen in the media panel or Settings.
        media_visualizer = "wave",
    },
}

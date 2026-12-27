-- The login screen's Hyprland; `start` picks it. Not the desktop's config.
hl.on("hyprland.start", function()
    hl.exec_cmd("$MANTLE_LOGIN; hyprctl dispatch 'hl.dsp.exit()'")
end)
hl.env("XCURSOR_THEME", "Bibata-Modern-Ice")
hl.config({
    input = { numlock_by_default = true },
    animations = { enabled = false },
    misc = { disable_hyprland_logo = true, disable_splash_rendering = true, disable_watchdog_warning = true },
    ecosystem = { no_update_news = true, no_donation_nag = true },
})

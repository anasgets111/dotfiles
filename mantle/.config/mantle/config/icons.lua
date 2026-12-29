-- Glyphs the shell draws by name: Material Symbols Rounded codepoints for `text`, which takes
-- `foreground`. A themed `icon` raster keeps its own colours and cannot be tinted. `components/glyph`
-- and `icon_button` draw them in `theme.symbol_font`; the text chain's Nerd Font maps the same
-- private-use range to other pictures. `\u{...}` keeps the source ASCII; the comment is the ligature.
local icons            = {}

icons.power            = "\u{E8AC}" -- power_settings_new
icons.restart          = "\u{F053}" -- restart_alt
icons.logout           = "\u{E9BA}" -- logout
icons.lock             = "\u{E88D}" -- lock
icons.sleep            = "\u{F037}" -- mode_standby
icons.settings         = "\u{E8B8}" -- settings
icons.launcher         = "\u{E5C3}" -- apps
icons.windows          = "\u{E6FA}" -- select_window
icons.web              = "\u{E894}" -- language, the launcher's open-link row
icons.search           = "\u{E8B6}" -- search
icons.calc             = "\u{EA5F}" -- calculate
icons.wallpaper        = "\u{E251}" -- image
icons.palette          = "\u{E40A}" -- palette
icons.calendar         = "\u{E935}" -- calendar_today
icons.refresh          = "\u{E5D5}" -- refresh

-- Updates.
icons.updating         = "\u{E627}" -- sync
icons.checking         = icons.updating
icons.update_err       = "\u{E629}" -- sync_problem
icons.updates          = "\u{E171}" -- download
icons.download         = icons.updates

-- `battery_levels` runs 1..5, empty to full.
icons.battery_ac       = "\u{E63C}"
icons.battery_pending  = "\u{F67D}" -- battery_status_good
icons.battery_levels   = { "\u{EBD9}", "\u{EBE0}", "\u{EBE2}", "\u{EBD2}", "\u{E1A4}" }
-- battery_charging_20, _30, _50, _60, _80, _90, _full.
icons.battery_charging = { "\u{F0A2}", "\u{F0A3}", "\u{F0A4}", "\u{F0A5}", "\u{F0A6}", "\u{F0A7}", "\u{E1A3}" }
icons.charge_limit     = "\u{F24B}" -- battery_android_frame_shield
icons.charge_full      = "\u{EA0B}" -- bolt
icons.battery_health   = "\u{F6E9}" -- ecg_heart

icons.brightness       = "\u{E1AE}" -- brightness_medium
icons.keyboard         = "\u{E312}" -- keyboard
icons.enter            = "\u{E31B}" -- keyboard_return
icons.caps_lock        = "\u{E318}" -- keyboard_capslock
icons.num_lock         = "\u{E0BC}" -- dialpad
icons.speaker          = "\u{E32D}" -- speaker
icons.check            = "\u{E5CA}" -- check
icons.check_circle     = "\u{E86C}" -- check_circle
icons.auto             = "\u{E028}" -- autorenew, an app that follows the default device
icons.music_note       = "\u{E3A1}" -- music_note
icons.media            = icons.music_note
-- The bar's media visualizers, for the panel button that switches to one.
icons.waveform         = "\u{E1B8}" -- graphic_eq
icons.chart_bar        = "\u{E26B}" -- bar_chart
icons.headphones       = "\u{E310}" -- headphones
icons.headset          = "\u{E311}" -- headset_mic
icons.phone            = "\u{E0B0}" -- call
icons.television       = "\u{E333}" -- tv
icons.usb              = "\u{E1E0}" -- usb
icons.webcam           = "\u{E04B}" -- videocam
icons.display          = "\u{EF5B}" -- monitor

-- Volume by level. `vol_none` is no output device at all.
icons.vol_none         = "\u{E710}" -- no_sound
icons.vol_muted        = "\u{E04F}" -- volume_off
icons.vol_zero         = "\u{E04E}" -- volume_mute
icons.vol_low          = "\u{E04D}" -- volume_down
icons.vol_high         = "\u{E050}" -- volume_up
icons.mic              = "\u{E029}" -- mic
icons.mic_muted        = "\u{E02B}" -- mic_off
icons.camera           = icons.webcam
icons.screenshare      = "\u{E0E2}" -- screen_share

-- `wifi` runs 1..4, weakest to strongest. `lan_off` is networking switched off as a whole.
icons.wifi             = { "\u{EBE4}", "\u{EBD6}", "\u{EBE1}", "\u{E1D8}" }
icons.wifi_off         = "\u{E1DA}"
icons.wifi_none        = "\u{F0B0}"
icons.ethernet         = "\u{EB2F}" -- lan
icons.lan              = icons.ethernet
icons.lan_off          = "\u{F239}" -- signal_disconnected

icons.bt_off           = "\u{E1A9}" -- bluetooth_disabled
icons.bt_on            = "\u{E1A7}" -- bluetooth
icons.bt_conn          = "\u{E1A8}" -- bluetooth_connected
-- Discoverable on and off.
icons.bt_visible       = "\u{E417}" -- visibility
icons.bt_hidden        = "\u{E8F5}" -- visibility_off

-- KDE Connect: the bar glyph with or without a linked phone, signal bars 0..4, and the row actions.
icons.phone_link       = "\u{E0D4}" -- smartphone
icons.phone_link_off   = "\u{E201}" -- mobile_off
icons.phone_charging   = "\u{F19D}" -- mobile_charge
icons.cellular         = { [0] = "\u{F0A8}", "\u{F0A9}", "\u{F0AA}", "\u{F0AB}", "\u{E1C8}" }
icons.ring             = "\u{E0D1}" -- ring_volume
icons.clipboard_send   = "\u{EA8E}" -- content_paste_go
icons.folder_open      = "\u{E2C8}" -- folder_open
icons.eject            = "\u{E8FB}" -- eject
-- A command a phone can run here, and the row that adds one.
icons.command          = "\u{EB8E}" -- terminal
icons.plus             = "\u{E145}" -- add

icons.bell             = "\u{E7F4}" -- notifications
icons.bell_active      = "\u{E7F7}" -- notifications_active
icons.bell_off         = "\u{E7F6}" -- notifications_off

icons.play             = "\u{E037}" -- play_arrow
icons.pause            = "\u{E034}" -- pause
icons.previous         = "\u{E045}" -- skip_previous
icons.next             = "\u{E044}" -- skip_next
icons.stop             = "\u{E047}" -- stop
icons.shuffle          = "\u{E043}" -- shuffle
icons.repeat_all       = "\u{E9D6}" -- repeat_on
icons.repeat_one       = "\u{E9D7}" -- repeat_one_on
icons.repeat_off       = "\u{E040}" -- repeat
icons.raise            = "\u{E895}" -- open_in_new
icons.player_switch    = "\u{E8D4}" -- swap_horiz
icons.queue            = "\u{E03D}" -- queue_music
icons.cpu              = "\u{E322}" -- memory
icons.gpu              = "\u{E30D}" -- developer_board
icons.disk             = "\u{F80E}" -- hard_drive

-- One per Bluetooth `category`, so a mouse or headset does not get the generic glyph.
icons.device           = {
    keyboard   = icons.keyboard,
    mouse      = "\u{E323}", -- mouse
    headphones = icons.headphones,
    headset    = icons.headset,
    phone      = icons.phone_link,
    computer   = "\u{E30A}", -- computer
    tablet     = "\u{E32F}", -- tablet
    generic    = icons.bt_on,
}

-- `idle` means nothing holds the system awake, `idle_held` an app's hold, and `awake` the coffee cup
-- of a manual hold.
icons.idle             = "\u{E1F9}" -- bedtime
icons.idle_held        = "\u{E291}" -- bedtime_off
icons.awake            = "\u{EFEF}" -- coffee

icons.copy             = "\u{E14D}" -- content_copy
icons.trash            = "\u{E872}" -- delete

-- The WMO code bucketed into six glyphs.
icons.weather_sunny    = "\u{E81A}" -- sunny
icons.weather_cloud    = "\u{E2BD}" -- cloud
icons.weather_fog      = "\u{E818}" -- foggy
icons.weather_rain     = "\u{F176}" -- rainy
icons.weather_snow     = "\u{E2CD}" -- weather_snowy
icons.weather_storm    = "\u{EBDB}" -- thunderstorm

-- Screen recorder: the bar's idle circle, paused, and the two captures the panel can start.
icons.record_start     = "\u{E061}" -- fiber_manual_record
icons.record_paused    = "\u{E035}" -- pause_circle
icons.region           = "\u{F7D2}" -- screenshot_region
icons.screen           = "\u{EC08}" -- screenshot_monitor
icons.tune             = "\u{E429}" -- tune
icons.folder_play      = "\u{E04A}" -- video_library

icons.warning          = "\u{E002}" -- warning
icons.close            = "\u{E14C}" -- close

-- Collapsed rows point right rather than up, because the row opens downwards and nothing above it
-- moves. `send` submits a notification's inline reply.
icons.chevron_up       = "\u{E5CE}" -- expand_less
icons.chevron_down     = "\u{E5CF}" -- expand_more
icons.chevron_right    = "\u{E409}" -- chevron_right
icons.send             = "\u{E163}" -- send

return icons

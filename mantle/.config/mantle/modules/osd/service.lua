-- A card for two seconds on a system change. Push-driven, so a volume key, `wpctl` and the bar
-- button share it. `level` selects the shape (track versus glyph and words); `modules/osd/popup.lua`
-- only draws. A less important card is dropped for the first second of a higher-priority one, which is what
-- keeps the charger edge's brightness step from replacing "charger connected".
local theme = require("config.theme")
local icons = require("config.icons")
local airplane = require("lib.airplane")
local audio_lib = require("lib.audio")
local idle = require("lib.idle")

local osd = {}

-- Priority order, lower first. Toggles a key press asked for outrank levels, so a held volume key
-- cannot swallow caps lock. Unlisted kinds are least important.
local PRIORITY = {
    battery = 0,
    -- Above Bluetooth and the headphones, which go with it.
    airplane = 0,
    audio_device = 1,
    microphone = 2,
    networking = 2,
    bluetooth = 2,
    dnd = 2,
    locks = 2,
    layout = 2,
    volume = 3,
    brightness = 3,
    backlight = 3,
}

-- `at`, when it was shown, also makes the same card twice running a change.
osd.entry = state("osd_entry", { kind = "", glyph = "", text = "" })
osd.visible = pulse(osd.entry, 2000)
-- How long a card outranks a lesser one: what follows from the same event comes within this, a key press after it.
local RULING_SECONDS = 1

-- `entry` is `{ glyph, text, level?, color? }`; `level`, in percent, selects the track layout and may pass 100.
function osd.show(kind, entry)
    local current, now = osd.entry:get(), mantle.clock:now()
    if now - (current.at or 0) < RULING_SECONDS and current.kind ~= kind and (PRIORITY[kind] or 9) > (PRIORITY[current.kind] or 9) then
        return
    end
    entry.kind, entry.at = kind, now
    -- Hidden, the track keeps the level it last drew: a new card starts at its own, not from that one.
    entry.glides = osd.visible:get() and current.kind == kind
    osd.entry:set(entry)
end

-- An off state greys the glyph, so "Caps lock off" and "Caps lock on" differ before the words.
local function toggle(kind, on, what, glyph_on, glyph_off)
    osd.show(kind, {
        glyph = not on and glyph_off or glyph_on,
        text = what .. (on and " on" or " off"),
        color = not on and theme.DIM or nil,
    })
end

local function percent_level(kind, glyph, percent)
    osd.show(kind, { glyph = glyph, text = string.format("%d%%", percent), level = percent, color = theme.YELLOW })
end

-- Every handler skips the first push (`previous == nil`): it reports learned state, not a change.

mantle.audio:on_change(function(audio, previous)
    if previous == nil then
        return
    end
    local sink, previous_sink = audio_lib.default_sink(audio), audio_lib.default_sink(previous)
    local percent = sink and sink.volume and math.floor(sink.volume + 0.5)
    local was = previous_sink and previous_sink.volume and math.floor(previous_sink.volume + 0.5)
    if percent and was and (sink.muted ~= previous_sink.muted or percent ~= was) then
        -- Muted keeps the level and greys it: the volume is still set, only silenced.
        osd.show("volume", {
            glyph = audio_lib.volume_glyph(audio),
            text = sink.muted and "Muted" or string.format("%d%%", percent),
            level = percent,
            color = sink.muted and theme.DIM or nil,
        })
    end
    if sink and sink.name ~= (previous_sink and previous_sink.name) then
        osd.show("audio_device", {
            glyph = audio_lib.audio_device_glyph(sink, false),
            text = audio_lib.device_name(sink),
        })
    end
    local source, previous_source = audio_lib.active_device(audio.sources), audio_lib.active_device(previous.sources)
    if source and previous_source and source.id == previous_source.id and source.muted ~= previous_source.muted then
        osd.show("microphone", {
            glyph = source.muted and icons.mic_muted or icons.mic,
            text = source.muted and "Microphone muted" or "Microphone on",
            color = source.muted and theme.DIM or nil,
        })
    end
end)

-- Its slider in Settings says it already, and a drag would keep the card up. The last push comes after the release.
local dragging = state("settings_brightness_dragging", false)
local released = pulse(dragging, 1000)
mantle.brightness:on_change(function(brightness, previous)
    if previous and not (dragging:get() or released:get()) and brightness.percent ~= previous.percent then
        percent_level("brightness", icons.brightness, brightness.percent)
    end
end)

mantle.network:on_change(function(network, previous)
    if previous and network.networking_enabled ~= previous.networking_enabled then
        toggle("networking", network.networking_enabled, "Networking", icons.lan, icons.lan_off)
    end
end)

mantle.radio:on_change(function(radio, previous)
    if previous and airplane.is_on(radio) ~= airplane.is_on(previous) then
        toggle("airplane", airplane.is_on(radio), "Airplane mode", icons.airplane)
    end
end)

mantle.bluetooth:on_change(function(bluetooth, previous)
    -- An adapter that drops out, as after sleep, reads as off too.
    if previous and bluetooth.available and previous.available and bluetooth.enabled ~= previous.enabled then
        toggle("bluetooth", bluetooth.enabled, "Bluetooth", icons.bt_on, icons.bt_off)
    end
end)

mantle.notifications:on_change(function(notifications, previous)
    if previous and notifications.dnd ~= previous.dnd then
        toggle("dnd", notifications.dnd, "Do Not Disturb", icons.bell_off, icons.bell)
    end
end)

-- The idle stage moves the keyboard light with the screens; that is not a key press.
local blank_edge = pulse(idle.blanked, 1000)

mantle.keyboard:on_change(function(keyboard, previous)
    if previous == nil then
        return
    end
    if keyboard.active_layout ~= previous.active_layout and keyboard.active_layout ~= "" then
        osd.show("layout", { glyph = icons.keyboard, text = keyboard.active_layout })
    end
    if keyboard.caps_lock ~= previous.caps_lock then
        toggle("locks", keyboard.caps_lock, "Caps Lock", icons.caps_lock)
    end
    if keyboard.num_lock ~= previous.num_lock then
        toggle("locks", keyboard.num_lock, "Num Lock", icons.num_lock)
    end
    if keyboard.scroll_lock ~= previous.scroll_lock then
        toggle("locks", keyboard.scroll_lock, "Scroll Lock", icons.keyboard)
    end
    if keyboard.backlight_percent and keyboard.backlight_percent ~= previous.backlight_percent
        and not blank_edge:get() then
        percent_level("backlight", icons.keyboard, keyboard.backlight_percent)
    end
end)

return osd

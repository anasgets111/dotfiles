-- The surface list. `config/` holds tokens, `components/` reusable widgets, `lib/` node-free
-- functions, and `modules/` assembles them. Capabilities push their own signals on `mantle`, so
-- there is no data layer here.
--
-- Editing reloads in place. Changing a surface's `id`/`layer`/`anchor`/`output`/`namespace`
-- rebuilds that surface; other edits update it live.
--
-- Bind every `require` to a local: in a table it expands its second return value and fails with
-- `error converting Lua string to table`.

-- The font chain has to precede text measurement, and is read once at startup: editing it changes
-- nothing until a restart. Without it the engine resolves `sans-serif` and Nerd Font glyphs go tofu.
fonts {
    "CaskaydiaCove Nerd Font Propo",
    "Noto Sans",
    "Noto Color Emoji",
}

local wallpaper = require("modules.global.wallpaper")
local notifications = require("modules.notification.popup")
local osd = require("modules.osd.popup")
local panel_host = require("modules.shell.panel_host")
local modal_host = require("modules.global.modal_host")
local lock_screen = require("modules.global.lock")
local polkit_dialog = require("modules.global.polkit")
local bluetooth_pairing = require("modules.global.bluetooth_pairing")
-- Not surfaces: these run the battery effects, the idle clock's actions, the wallpaper colours and the
-- login screen's copy of them.
require("modules.global.power_events")
require("modules.global.idle")
require("lib.app_colours")
require("lib.login_theme")
-- Declared on every load, so a list emptied in `config/audio.lua` removes its devices.
local audio_config = require("config.audio")
mantle.audio:set_virtual_devices(audio_config.virtual_devices)

local surfaces = {
    wallpaper.desktop,
    wallpaper.overview,
    notifications,
    osd,
    panel_host.host,
    modal_host,
    lock_screen,
    polkit_dialog,
    bluetooth_pairing,
}
table.move(panel_host.tooltips, 1, #panel_host.tooltips, #surfaces + 1, surfaces)

return surfaces

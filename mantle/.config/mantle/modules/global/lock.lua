-- The lock screen: `components/lock_scene.lua` with the desktop's wallpaper, identity and weather.
local theme       = require("config.theme")
local util        = require("lib.util")
local wallpaper   = require("lib.wallpaper")
local cell        = require("components.cell")
local lock_scene  = require("components.lock_scene")
local identity    = require("lib.identity")
local weather     = require("lib.weather")
local store       = require("lib.store")

-- Keep the lock until the card's exit finishes, plus scheduling slack.
local LEAVE_SLACK = 60
mantle.lock:set_unlock_animation(theme.animation_slow_ms + LEAVE_SLACK)

-- The subtree survives unlock; both entry and exit need an explicit target.
local up = mantle.lock:map(function(lock)
    return lock.active and not lock.unlocking
end, false)

-- Outranks the prompt's own feedback while the lock is coming up or going away.
local function lock_status(lock)
    if not lock.active then
        return "Locking…"
    end
    return lock.unlocking and "Unlocking…" or nil
end

-- One secure field per output, armed on compositor focus.
local function content(output)
    return lock_scene.scene({
        up = up,
        clock_24h = store.clock_24h,
        wallpaper = wallpaper.path_of(output),
        fit = wallpaper.fit_of(output),
        -- Thaw halfway on exit to avoid a sharp flash under the fading card.
        frost = util.lift(mantle.lock, function(lock)
            if not lock.active then
                return { backdrop = { blur = 0 } }
            end
            return { backdrop = { blur = lock.unlocking and theme.blur.wallpaper / 2 or theme.blur.wallpaper } }
        end),
        prompt = {
            capability = "lock",
            slot = "lock-unlock-" .. output,
            idle = "Press Enter to unlock",
            status = lock_status,
            badge = cell(util.bold(identity.initials), theme.FG, theme.font.md, {
                width = "fill", align = "center", align_v = "center",
            }),
            title = identity.full_name,
            title_size = theme.font.lg,
            subtitle = identity.account,
        },
        lead = lock_scene.status_item(
            computed({ weather.code, weather.night }, weather.glyph),
            weather.temperature:map(function(celsius)
                return string.format("%d°C", celsius or 0)
            end),
            -- Gated on the code: zero degrees is a real reading.
            weather.code:map(function(code)
                return (code or -1) >= 0
            end)
        ),
    })
end

-- Declared, not open: no Wayland object exists until `mantle.lock:lock()`, and then the
-- compositor creates one surface per output.
return lock {
    id = "lock_screen",
    child = content,
}

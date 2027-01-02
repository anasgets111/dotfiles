-- The scene the lock and login screens share: clock, password card and status over a frosted wallpaper.
-- The login's account draws it too, so nothing here may read `$HOME` or `lib/store.lua`.
local theme           = require("config.theme")
local util            = require("lib.util")
local battery_lib     = require("lib.battery")
local network_lib     = require("lib.network")
local cell            = require("components.cell")
local glyph           = require("components.glyph")
local panel_card      = require("components.panel_card")
local password_prompt = require("components.password_prompt")
local scrim           = require("components.scrim")

local STAGGER         = 90
local CLOSED_SCALE    = 0.94

-- Stagger entry; exit together inside the engine's unlock window.
local function entering(up, props, order, offset, scale)
    props.opacity = util.choose(up, 1, 0)
    props.translate = util.lift(up, function(on)
        return { y = on and 0 or offset }
    end)
    props.scale = scale and util.choose(up, 1, CLOSED_SCALE) or nil
    props.animate = util.lift(up, function(on)
        local delay = on and order * STAGGER or 0
        return {
            opacity = { duration = theme.animation_slow_ms, easing = "out_cubic", delay = delay, from = 0 },
            translate = { duration = theme.animation_very_slow_ms, easing = "out_cubic", delay = delay, from = { y = offset } },
            scale = scale and
                { duration = theme.animation_very_slow_ms, easing = "out_cubic", delay = delay, from = CLOSED_SCALE } or
                nil,
        }
    end)
    return props
end

local function status_item(icon_glyph, label, visible)
    return row {
        spacing = theme.spacing.xs,
        visible = visible,
        align_v = "center",
        children = {
            glyph(icon_glyph, theme.DIM, theme.icon.md, { align_v = "center" }),
            cell(label, theme.FG, theme.font.sm, { align_v = "center" }),
        },
    }
end

-- Bold hours and regular minutes; only 24-hour time has a leading zero.
local function clock_runs(time, full)
    local now = os.date("*t", time)
    return {
        { text = full and string.format("%02d", now.hour) or tostring((now.hour - 1) % 12 + 1), bold = true },
        { text = string.format(":%02d", now.min) },
    }
end

---@class LockSceneOpts
---@field clock_24h Signal<boolean>
---@field up boolean|Signal<boolean> Shown; false plays the exit.
---@field wallpaper string|Bound
---@field fit string|Bound
---@field frost table|Bound The scrim's effect over the wallpaper.
---@field prompt PasswordPromptOpts
---@field lead table First in the status row.
---@field over? table Drawn above everything.

---@param opts LockSceneOpts
local function scene(opts)
    local up = opts.up
    local clock = computed({ mantle.clock, opts.clock_24h }, function(system, full)
        return clock_runs(system.time, full)
    end, clock_runs(nil, opts.clock_24h:get()))
    local time = column(entering(up, {
        align_h = "center",
        spacing = theme.spacing.xs,
        children = {
            cell(clock, theme.FG, theme.lock_clock, { align = "center" }),
            -- Lua rejects `%-d`; read the unpadded day from the date table.
            cell(util.label(mantle.clock, function(system)
                return string.format("%s %d", os.date("%A, %B", system.time), os.date("*t", system.time).day)
            end), theme.DIM, theme.font.lg, { align = "center" }),
        },
    }, 0, -theme.spacing.md))

    local card = panel_card({ password_prompt(opts.prompt) }, {
        width = theme.dialog_width,
        align_h = "center",
        padding = theme.spacing.xl,
        background = theme.with_opacity(theme.ELEVATED, theme.opacity.medium),
        glass = true,
        radius = theme.radius.xl,
        effect = { backdrop = { blur = theme.blur.card } },
    })

    -- Context, not a control, so it sits on the wallpaper at the bottom edge.
    local status = row(entering(up, {
        align_h = "center",
        align_v = "end",
        margin = { bottom = theme.spacing.xl * 2 },
        spacing = theme.spacing.xl,
        children = {
            opts.lead,
            status_item(mantle.battery:map(battery_lib.glyph, battery_lib.glyph()),
                util.label(mantle.battery, function(battery) return string.format("%d%%", battery.percent) end),
                mantle.battery:map(function(battery) return battery.present end, false)),
            status_item(mantle.network:map(network_lib.glyph, network_lib.glyph()),
                util.label(mantle.network, function(network) return network.ssid or "Offline" end)),
        },
    }, 2, theme.spacing.md))

    return rect {
        width = "fill",
        height = "fill",
        -- Opaque through the exit: `ext_session_lock_v1` hides every client and niri paints solid
        -- red underneath, which a fade would reveal during the unlock.
        background = theme.BG,
        children = {
            -- Reuse the desktop texture; `source_blur` would decode a second copy.
            image { source = opts.wallpaper, fit = opts.fit, width = "fill", height = "fill", async = true },
            scrim(nil, {
                effect = opts.frost,
                animate = { effect = { duration = theme.animation_slow_ms, easing = "out_cubic", from = {} } },
            }),
            column {
                align_h = "center",
                align_v = "center",
                spacing = theme.spacing.xl * 2,
                children = {
                    time,
                    column(entering(up, { align_h = "center", children = { card } }, 1, -theme.spacing.md, true)),
                },
            },
            status,
            opts.over,
        },
    }
end

return { scene = scene, status_item = status_item }

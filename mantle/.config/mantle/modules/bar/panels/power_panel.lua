-- Lock and Sleep run at once. The three that end the session count down ten seconds first, and ask before
-- that while an update runs.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local ui_state = require("lib.ui_state")
local power = require("lib.power")
local cell = require("components.cell")
local glyph = require("components.glyph")
local tile = require("components.tile")
local tooltip = require("components.tooltip")
local countdown = require("components.countdown")
local action_button = require("components.action_button")
local panel_header = require("components.panel_header")

local KIND = "power"
local SECONDS = 10
-- What appears under the pointer ignores the second half of a double-click.
local SETTLE_SECONDS = 0.6

local ENDINGS = {
    { key = "log_out",   label = "Log out",   doing = "Logging out in",  icon = icons.logout,  run = power.log_out },
    { key = "restart",   label = "Restart",   doing = "Restarting in",   icon = icons.restart, run = power.restart },
    { key = "power_off", label = "Power off", doing = "Powering off in", icon = icons.power,   run = power.power_off },
}
local function ending(key)
    return util.find(ENDINGS, function(item) return item.key == key end)
end

-- What was picked, `""` for nothing; whether it still waits for an answer; and when what is on show was drawn. The
-- deadline is `mantle.clock:now()`'s, so setting the clock cannot fire it.
local picked = state("power_picked", "")
local asking = state("power_asking", false)
local shown_at = state("power_shown_at", 0)
local deadline = shown_at:map(function(at) return at + SECONDS end)
local seconds_left = computed({ mantle.clock, deadline }, function(system, at)
    return math.max(1, math.min(SECONDS, math.ceil(at - system.monotonic)))
end, SECONDS)

-- A panel that is closing or behind the lock screen counts for nothing.
local watched = computed({ ui_state.panel_showing(KIND), mantle.lock:map(function(lock) return lock.active end, false) },
    function(showing, locked) return showing and not locked end)

local function stop()
    picked:set("")
    asking:set(false)
    shown_at:set(mantle.clock:now())
end

local function settled()
    return mantle.clock:now() - shown_at:get() >= SETTLE_SECONDS
end

local function pick(key, warn)
    shown_at:set(mantle.clock:now())
    asking:set(warn)
    picked:set(key)
end

local function run()
    local item = watched:get() and ending(picked:get())
    stop()
    ui_state.close_panel()
    if item then item.run() end
end

mantle.clock:on_change(function(system)
    if picked:get() ~= "" and not asking:get() and system.monotonic >= deadline:get() then run() end
end)

-- Never unseen, and the question goes with the update it is about.
watched:on_change(function(seen) if not seen then stop() end end)
power.blocked_by_update:on_change(function(running) if not running and asking:get() then stop() end end)

local function at_once(key, label, icon)
    return tile {
        slot = "power-" .. key,
        size = "tall",
        icon = icon,
        label = label,
        on_activate = function()
            if not watched:get() then return end
            stop()
            ui_state.close_panel()
            power[key]()
        end,
    }
end

local tiles = row {
    width = "fill",
    spacing = theme.spacing.sm,
    children = util.map(ENDINGS, function(item)
        local picture = glyph(item.icon, theme.FG, theme.icon.lg, { align = "center" })
        -- This one glyph is drawn smaller than its neighbours; a lighter one, scaled, has their stroke.
        if item.key == "restart" then
            picture.scale, picture.font_variations = 1.25, util.with(theme.symbol_axes.outline, "wght", 400)
        end
        return tile {
            slot = "power-" .. item.key,
            size = "plain",
            picture = picture,
            label = item.label,
            on_activate = function()
                if watched:get() and settled() then pick(item.key, power.blocked_by_update:get() ~= false) end
            end,
        }
    end),
}

local function question(item)
    local function button(label, tone, act)
        return action_button(label, function() if settled() then act() end end, "power-ask-" .. label,
            { tone = tone, height = theme.tile_height })
    end
    return row {
        width = "fill",
        spacing = theme.spacing.sm,
        children = {
            row {
                width = "fill",
                height = theme.tile_height,
                radius = theme.radius.md,
                background = theme.with_opacity(theme.RED, 0.18),
                padding = { left = theme.spacing.lg, right = theme.spacing.sm },
                children = { column {
                    width = "fill",
                    align_v = "center",
                    children = {
                        cell(power.blocked_by_update:map(function(words) return words or "" end), theme.FG, theme.font.sm,
                            { bold = true, width = "fill" }),
                        cell(item.label .. " anyway?", theme.DIM, theme.font.xs, { width = "fill" }),
                    },
                } },
            },
            button(item.label, "danger", function() pick(item.key, false) end),
            button("Cancel", "plain", stop),
        },
    }
end

local function counting(item)
    return countdown {
        slot = "power-now",
        size = "tall",
        icon = item.icon,
        label = item.doing,
        seconds = seconds_left,
        total = SECONDS,
        on_now = function() if settled() then run() end end,
        on_cancel = function() if settled() then stop() end end,
    }
end

return {
    kind = KIND,
    spacing = theme.spacing.sm,
    -- Escape needs the keyboard, and it is what one reaches for when a countdown starts.
    keyboard = "exclusive",
    on_escape = function()
        local was = picked:get() ~= ""
        stop()
        return was
    end,
    tooltips = { tooltip {
        slot = "power-now",
        in_panel = true,
        text = picked:map(function(key)
            local item = ending(key)
            return item and "Click to " .. item.label:lower() .. " now" or ""
        end),
    } },
    body = {
        panel_header { title = "Power", bottom = theme.spacing.lg - theme.spacing.sm },
        row {
            width = "fill",
            spacing = theme.spacing.sm,
            children = { at_once("lock", "Lock", icons.lock), at_once("sleep", "Sleep", icons.sleep) },
        },
        rect {
            width = "fill",
            children = computed({ picked, asking }, function(key, warn)
                local item = ending(key)
                local node = not item and tiles or warn and question(item) or counting(item)
                node.id = not item and "tiles" or warn and "ask" or "count"
                return { node }
            end),
        },
    },
}

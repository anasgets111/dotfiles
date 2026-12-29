-- Lock and Sleep run at once. The three that end the session count down ten seconds first, and ask before
-- that while an update runs. What the system refuses comes back as a question.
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
    { key = "log_out",   label = "Log out",   doing = "Logging out in",  icon = icons.logout },
    { key = "restart",   label = "Restart",   doing = "Restarting in",   icon = icons.restart },
    { key = "power_off", label = "Power off", doing = "Powering off in", icon = icons.power },
}
local SLEEP = { key = "sleep", label = "Sleep" }
local function ending(key)
    return key == "sleep" and SLEEP or util.find(ENDINGS, function(item) return item.key == key end)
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

-- For the system's answer, which comes in a blink.
local waiting = false

local function stop()
    power.refused:set({})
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

local function run(key, anyway)
    if waiting or not watched:get() then return end
    waiting = true
    power.run(key, function(problem)
        waiting = false
        if not watched:get() then return end
        if not problem then return ui_state.close_panel() end
        stop()
        power.refused:set(problem)
    end, anyway)
end

mantle.clock:on_change(function(system)
    if picked:get() ~= "" and not asking:get() and system.monotonic >= deadline:get() then run(picked:get()) end
end)

-- Never unseen, and the question goes with the update it is about.
watched:on_change(function(seen) if not seen then stop() end end)
power.blocked_by_update:on_change(function(running) if not running and asking:get() then stop() end end)

local function at_once(key, label, icon, act)
    return tile {
        slot = "power-" .. key,
        size = "tall",
        icon = icon,
        label = label,
        on_activate = function()
            if not watched:get() then return end
            stop()
            act()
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
    local title, detail = power.question(item.label)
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
                        cell(title, theme.FG, theme.font.sm,
                            { bold = true, width = "fill", wrap = "word", max_lines = 2 }),
                        cell(detail, theme.DIM, theme.font.xs, { width = "fill" }),
                    },
                } },
            },
            button(item.label, "danger", function()
                local refused = power.refused:get()
                if refused.key then run(refused.key, refused.anyway) else pick(item.key, false) end
            end),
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
        on_now = function() if settled() then run(item.key) end end,
        on_cancel = function() if settled() then stop() end end,
    }
end

return {
    kind = KIND,
    spacing = theme.spacing.sm,
    -- Escape needs the keyboard, and it is what one reaches for when a countdown starts.
    keyboard = "exclusive",
    on_escape = function()
        local was = picked:get() ~= "" or power.refused:get().key ~= nil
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
            children = {
                at_once("lock", "Lock", icons.lock, function()
                    ui_state.close_panel()
                    power.lock()
                end),
                at_once("sleep", "Sleep", icons.sleep, function() run("sleep") end),
            },
        },
        rect {
            width = "fill",
            children = computed({ picked, asking, power.refused }, function(key, warn, refused)
                local item = ending(refused.key or key)
                warn = warn or refused.key ~= nil
                local node = not item and tiles or warn and question(item) or counting(item)
                node.id = not item and "tiles" or warn and "ask" or "count"
                return { node }
            end),
        },
    },
}

-- "How should it be used?" when a screen is plugged in, on every screen and above every window. What stands is
-- already lit, so leaving it alone is an answer too: the card goes by itself. "Monitor only" goes back unless
-- `screen_question` hears "Keep", since the new screen may show nothing.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local idle = require("lib.idle")
local settings = require("lib.settings")
local cell = require("components.cell")
local tile = require("components.tile")
local top_card = require("components.top_card")
local panel_action_icon = require("components.panel_action_icon")

local SECONDS = 15

-- The screen the card is about, "" for none.
local asked = state("new_screen", "")
-- The names already connected. A reload keeps them, so it asks nothing.
local known = state("new_screen_known", {})
-- What to turn on and off, one step per push: the last lit screen refuses to go before the next is lit.
local wanted = nil
-- The screen the last step went to. Each goes once: sent again before it shows, the engine holds back `keep`.
local sent = nil
-- Kept without asking: a screen that already worked stays lit. `screen_question` stays quiet meanwhile.
local safe = state("new_screen_safe", false)
-- A reload drops `wanted` and the timer that ends this.
safe:set(false)
local hovered = hover("new-screen")
-- Some monitors leave while the screens are off and come back with them. Not `linger`, which skips a dark
-- spell shorter than its own time.
local waking = pulse(idle.blanked, 10000)

local function names_of(outputs)
    local names = {}
    for _, output in ipairs(outputs) do names[output.name] = true end
    return names
end

local function step(outputs)
    for _, on in ipairs({ true, false }) do
        local late = wanted and util.find(outputs, function(output)
            return wanted[output.name] == on and output.enabled ~= on
        end)
        if late then
            if late.name ~= sent then
                sent = late.name
                mantle.outputs:set(late.name, { enabled = on })
            end
            return
        end
    end
    wanted = nil
end

mantle.outputs:on_change(function(now)
    local before = known:get()
    local names = names_of(now.outputs)
    known:set(names)
    if wanted and now.error then
        wanted = nil
        safe:set(false)
    end
    if wanted then step(now.outputs) end
    if safe:get() and not wanted then
        -- Refused while the new mode is still on its way; each second of the countdown tries again.
        if now.pending then mantle.outputs:keep() else safe:set(false) end
    end
    if asked:get() ~= "" and (#now.outputs < 2 or not names[asked:get()]) then asked:set("") end
    -- The first push, and screens that only woke, are not news.
    local lock = mantle.lock:get()
    if next(before) == nil or #now.outputs < 2 or idle.blanked:get() or waking:get() or lock and lock.active then return end
    local new = util.find(now.outputs, function(output) return not before[output.name] end)
    if new then asked:set(new.name) end
end)

-- A reload keeps the capability's value and pushes nothing.
local here = mantle.outputs:get()
if here and next(known:get()) == nil then known:set(names_of(here.outputs)) end

local M = {}

M.shown = asked:map(function(name) return name ~= "" end)
local waiting = computed({ M.shown, hovered }, function(on, held) return on and not held end)
local expiry
local function count_down()
    if expiry then expiry:cancel() end
    expiry = waiting:get() and timer(SECONDS * 1000, function() asked:set("") end) or nil
end
waiting:on_change(count_down)
-- A second screen gets the whole time, and a reload drops timers.
asked:on_change(count_down)
count_down()

local EMPTY = { name = "", choices = {}, now = "" }
-- Held, so the card keeps its words while it fades.
local view = util.hold(computed({ mantle.outputs, asked }, function(state, name)
    local new = util.find(state.outputs, function(output) return output.name == name end)
    if not new then return nil end
    local others = util.filter(state.outputs, function(output) return output.name ~= name end)
    local lit = util.filter(others, function(output) return output.enabled end)
    local laptop = #others == 1 and settings.screen_name(others[1].name, "") == "Laptop screen"
    return {
        id = name,
        name = settings.screen_name(name, new.description),
        others = util.map(others, function(output) return output.name end),
        lit = #lit > 0,
        laptop = laptop,
        now = not new.enabled and "old" or #lit == 0 and "new" or "both",
        choices = {
            { key = "both", label = "Extend" },
            { key = "old",  label = laptop and "Laptop only" or "Without it" },
            { key = "new",  label = laptop and "Monitor only" or "Only this one" },
        },
    }
end), EMPTY)

local giving_up
local function choose(key)
    local held = view:get()
    asked:set("")
    local outputs = mantle.outputs:get()
    if key == held.now or not outputs or #held.others == 0 then return end
    -- `keep` saves everything pending, so a change still being asked about is left to its question.
    safe:set(key ~= "new" and not outputs.pending)
    wanted, sent = { [held.id] = key ~= "old" }, nil
    if key == "new" then
        for _, name in ipairs(held.others) do wanted[name] = false end
    elseif not held.lit then
        -- One is enough: the rest are off because you turned them off.
        wanted[held.others[1]] = true
    end
    step(outputs.outputs)
    -- A screen pulled out meanwhile must not leave the next change kept unasked. Longer than the engine's own 5 s.
    if giving_up then giving_up:cancel() end
    giving_up = timer(8000, function()
        wanted = nil
        safe:set(false)
    end)
end

-- The two screens side by side: a lit one is filled, one that goes dark is an outline.
local UNIT = theme.spacing.xs
local function picture(key, laptop, ink)
    local function display(width, height, on, foot)
        return column { align_v = "end", children = {
            rect {
                width = width, height = height, radius = theme.radius.sm / 2,
                background = on and ink or theme.CLEAR,
                border_width = theme.border_width * 1.5, border_color = on and ink or theme.DIM,
            },
            foot(on),
        } }
    end
    local function base(width)
        return function(on)
            return rect { width = width, height = 2, margin = { top = 2 }, radius = 1, align_h = "center", background = on and ink or theme.DIM }
        end
    end
    return row {
        spacing = UNIT * 1.5,
        align_h = "center",
        children = {
            display(UNIT * 6, UNIT * 4, key ~= "new", base(laptop and UNIT * 8 or UNIT * 3)),
            display(UNIT * 10, UNIT * 6, key ~= "old", base(UNIT * 4)),
        },
    }
end

local close = panel_action_icon(icons.close, function() asked:set("") end, { slot = "new-screen-close" })
local NOW = { both = "Both screens are on", new = "Only this one is on" }
local title = column { width = "fill", align_v = "center", children = {
    cell(view:map(function(held) return held.name .. " connected" end), theme.FG, theme.font.md, { bold = true, width = "fill" }),
    cell(view:map(function(held)
        return NOW[held.now] or held.laptop and "Only the laptop is on" or "It is off"
    end), theme.DIM, theme.font.sm, { width = "fill" }),
} }

local tiles = row {
    width = "fill",
    homogeneous = true,
    spacing = theme.spacing.sm,
    children = view:map(function(held)
        return util.map(held.choices, function(choice)
            local on = choice.key == held.now
            return tile {
                slot = "new-screen-" .. choice.key,
                size = "tall",
                picture = picture(choice.key, held.laptop, on and theme.ACCENT or theme.FG),
                label = choice.label,
                selected = view:map(function(now) return now.now == choice.key end),
                on_activate = function() choose(choice.key) end,
            }
        end)
    end),
}

M.surface = top_card {
    id = "new_screen",
    shown = M.shown,
    hover = hovered,
    leaving = { signal = waiting, ms = SECONDS * 1000 },
    children = {
        row { width = "fill", align_v = "center", spacing = theme.spacing.sm, children = { title, close } },
        tiles,
    },
}

return M

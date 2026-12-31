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
-- The answer still landing, `{ wanted, sent, at }`, or `false`. `state`, since a screen that lights or goes dark
-- reloads the shell. `wanted` is what to turn on and off by name, one step per push: the last lit screen refuses to go
-- before the next is lit. `sent` is the screen the last step went to, at `at`: sent again before it shows, the engine
-- holds back `keep`.
---@type StateSignal<{ wanted: table<string, boolean>|false, sent?: string, at: integer }|false>
local answer = state("new_screen_answer", false)
-- Kept without asking: a screen that already worked stays lit. `screen_question` stays quiet meanwhile.
local safe = state("new_screen_safe", false)
local failed = state("screen_change_failed", false)
local hovered = hover("new-screen")
-- Some monitors leave while the screens are off and come back with them. Not `linger`, which skips a dark
-- spell shorter than its own time.
local waking = pulse(idle.blanked, 10000)

local function names_of(outputs)
    local names = {}
    for _, output in ipairs(outputs) do names[output.name] = true end
    return names
end

-- Longer than the engine's own 5 s. A screen pulled out must not leave the next change kept unasked.
local GIVE_UP = 8
---@type TimerHandle?
local giving_up = nil
local function stop()
    if giving_up then giving_up:cancel() end
    giving_up = nil
    answer:set(false)
    safe:set(false)
end
local function hold(wanted, sent)
    answer:set({ wanted = wanted, sent = sent, at = os.time() })
    if giving_up then giving_up:cancel() end
    giving_up = timer(GIVE_UP * 1000, stop)
end

-- Takes the answer one step on.
local function step(now)
    local held = answer:get()
    if not held then return end
    -- By the clock too, for one a reload or a sleep left behind.
    local age = os.time() - held.at
    if age < 0 or age > GIVE_UP then return stop() end
    if held.wanted and now.error then
        failed:set(true)
        return stop()
    end
    for _, on in ipairs({ true, false }) do
        local late = held.wanted and util.find(now.outputs, function(output)
            return held.wanted[output.name] == on and output.enabled ~= on
        end)
        if late then
            if late.name ~= held.sent then
                hold(held.wanted, late.name)
                mantle.outputs:set(late.name, { enabled = on })
            end
            return
        end
    end
    if not (safe:get() and now.pending) then return stop() end
    -- Refused while the new mode is still on its way; each second of the countdown tries again.
    if held.wanted then answer:set(util.with(held, "wanted", false)) end
    mantle.outputs:keep()
end

mantle.outputs:on_change(function(now)
    local before = known:get()
    local names = names_of(now.outputs)
    known:set(names)
    step(now)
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
if answer:get() and here then
    giving_up = timer(GIVE_UP * 1000, stop)
    step(here)
end

-- Mantle turns a screen kept off dark again beside any other, so a laptop kept off for one monitor would go dark next
-- to the next. Alone again, its "off" is forgotten. Not while the screens are off or just woke: the monitor may only
-- have left with them.
local alone = computed({ mantle.outputs, idle.blanked, waking }, function(now, blanked, woke)
    local only = now.outputs[1]
    return #now.outputs == 1 and only.enabled and only.saved and only.saved.enabled == false and not blanked and not woke
        and settings.screen_name(only.name, "") == "Laptop screen" and only.name or ""
end, "")
---@type TimerHandle?
local forgetting = nil
local function forget_off()
    if forgetting then forgetting:cancel() end
    -- The engine keeps nothing until its own relighting has settled, which takes 5 s.
    forgetting = alone:get() ~= "" and timer(6000, function()
        local name, now = alone:get(), mantle.outputs:get()
        if name == "" or not now or now.pending then return end
        safe:set(true)
        hold(false)
        mantle.outputs:set(name, { enabled = true })
        mantle.outputs:keep()
    end) or nil
end
alone:on_change(forget_off)
forget_off()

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

local function choose(key)
    local held = view:get()
    asked:set("")
    local outputs = mantle.outputs:get()
    if key == held.now or not outputs or #held.others == 0 then return end
    -- `keep` saves everything pending, so a change still being asked about is left to its question.
    safe:set(key ~= "new" and not outputs.pending)
    local wanted = { [held.id] = key ~= "old" }
    if key == "new" then
        for _, name in ipairs(held.others) do wanted[name] = false end
    elseif not held.lit then
        -- One is enough: the rest are off because you turned them off.
        wanted[held.others[1]] = true
    end
    hold(wanted)
    -- An older change's error is not this one's.
    step(util.with(outputs, "error", nil))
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

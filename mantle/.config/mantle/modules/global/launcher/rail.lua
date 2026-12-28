-- The mode rail: the search pill shrinks while five buttons bud out of its end and melt apart.
-- Walked as keyframes, since the springs have no engine easing.
local theme = require("config.theme")
local icons = require("config.icons")
local glyph = require("components.glyph")
local util = require("lib.util")

local M = {}

-- 31 steps keep each keyframe a whole 20 ms.
local MS = 620
local STEPS = 31

local SIZE = theme.launcher_search_height
local GAP = theme.launcher_mode_gap
local SLOT = SIZE + GAP
-- The pill's width with the rail open, beside five buttons.
local OPEN_WIDTH = theme.launcher_width - 5 * SLOT

local MODES = {
    { id = "apps",       label = "Apps",       icon = icons.launcher },
    { id = "windows",    label = "Windows",    icon = icons.windows },
    { id = "wallpapers", label = "Wallpapers", icon = icons.wallpaper },
    { id = "calc",       label = "Calculator", icon = icons.calc },
    { id = "web",        label = "Web",        icon = icons.web },
}

M.open = state("launcher_rail", false)
local open = M.open
-- The button keys point at while `open`.
local focus = state("launcher_rail_focus", 1)
local moving = pulse(open, MS)

local function smoothstep(value)
    local amount = math.max(0, math.min(1, value))
    return amount * amount * (3 - 2 * amount)
end

-- A damped step, scaled to land on 1 at progress 1.
local function response(progress, delay_time, decay, frequency, phase)
    local function at(time)
        return 1 - math.exp(-decay * time) * (math.cos(frequency * time) + phase * math.sin(frequency * time))
    end
    return at(math.max(0, progress - delay_time)) / at(1 - delay_time)
end

local function growth(index, progress)
    if index == 1 then
        return response(progress, 0.055, 10.5, 10.5, 1)
    end
    local rate = ({ 3.8, 3.1, 2.7, 2.4 })[index - 1]
    return response(progress, 0, rate, rate, 0)
end

-- Delay, decay and frequency of each trailing button's travel out of the first.
local TRAVEL = { { 0.06, 7.2, 8.9 }, { 0.036, 5.4, 6.2 }, { 0.032, 5.4, 5.35 }, { 0.03, 5.4, 4.8 } }

-- How far button `index` sits from its resting slot.
local function offset(index, progress)
    local emerge = SIZE * 0.3 * (growth(1, progress) - 1)
    local travel = TRAVEL[index - 1]
    if not travel then
        return emerge
    end
    local delay_time, decay, frequency = table.unpack(travel)
    return emerge + (index - 1) * SLOT * (response(progress, delay_time, decay, frequency, decay / frequency) - 1)
end

local function reveal(index, progress)
    return smoothstep((progress - 0.36 - 0.025 * (index - 1)) / 0.19)
end

---The search pill's width at `progress`.
---@param progress number
---@return number
function M.width(progress)
    return theme.launcher_width - (theme.launcher_width - OPEN_WIDTH) * response(progress, 0, 6.2, 7.5, 0.4)
end

---The pill and its buttons as one melted outline.
---@param progress number
---@return Shape
function M.shape(progress)
    local parts = { { left = 0, top = 0, right = M.width(progress), bottom = SIZE, radius = SIZE / 2 } }
    for index = 1, 5 do
        local center = OPEN_WIDTH + GAP + (index - 1) * SLOT + SIZE / 2 + offset(index, progress)
        local half = SIZE / 2 * growth(index, progress)
        parts[index + 1] = {
            left = center - half,
            top = SIZE / 2 - half,
            right = center + half,
            bottom = SIZE / 2 + half,
            radius = 999
        }
    end
    -- One melt size for every joint, fading so the buttons part one after another, the first soonest.
    return {
        melt = GAP * 2.6 * smoothstep((progress - 0.12) / 0.15) * (1 - smoothstep((progress - 0.36) / 0.5)),
        parts = parts
    }
end

-- Where the current run started and when, so closing halfway turns back from there.
local from, started = 0, 0
open:on_change(function(on)
    local now = mantle.clock:now()
    local walked = (now - started) * 1000 / MS
    from = on and math.max(0, from - walked) or math.min(1, from + walked)
    started = now
end)

---Binds each `fields[prop](progress)` on `node` at rest and walks it as keyframes while the rail opens
---or closes. `extra`, plain or a signal, joins the animate table.
function M.bind(node, fields, extra)
    for prop, value in pairs(fields) do
        node[prop] = open:map(function(on)
            return value(on and 1 or 0)
        end)
    end
    node.animate = computed({ open, moving, extra or {} }, function(on, running, more)
        local run = {}
        local travel = (on and 1 or 0) - from
        local steps = math.ceil(math.abs(travel) * STEPS)
        if running and steps > 0 then
            for prop, value in pairs(fields) do
                local frames = {}
                for step = 0, steps do
                    frames[step + 1] = value(from + travel * step / steps)
                end
                run[prop] = { duration = MS / STEPS, easing = "linear", keyframes = frames }
            end
        end
        for key, value in pairs(more) do
            run[key] = value
        end
        return run
    end)
    return node
end

local hovers = {}
for index in ipairs(MODES) do hovers[index] = hover("launcher-mode-" .. index) end

---The label of the button under the pointer, nil without one.
M.pointed = computed({ open, table.unpack(hovers) }, function(on, ...)
    for index, entry in ipairs(MODES) do
        if on and select(index, ...) then return entry.label end
    end
end)

---The mode keys point at.
function M.focused()
    return MODES[focus:get()].id
end

---Tab opens the rail on the `current` mode; while it is open Tab and the arrows walk it. True for a key it took.
---@param key string
---@param current string
---@return boolean
function M.on_key(key, current)
    local tab = key == "Tab" or key == "ISO_Left_Tab"
    if open:get() and (tab or key == "Left" or key == "Right") then
        local step = (key == "ISO_Left_Tab" or key == "Left") and -1 or 1
        focus:set((focus:get() - 1 + step) % #MODES + 1)
    elseif tab then
        focus:set(1)
        for index, entry in ipairs(MODES) do
            if entry.id == current then focus:set(index) end
        end
        open:set(true)
    else
        return false
    end
    return true
end

---@param mode Signal<string>
---@param choose fun(id: string)
---@return table[]
function M.buttons(mode, choose)
    -- Not `util.linger`, which drops at once what closes before it has been open for `MS`.
    local shown = computed({ open, moving }, function(on, running) return on or running end)
    local nodes = {}
    for index, entry in ipairs(MODES) do
        local hovered = hovers[index]
        local selected = computed({ open, focus, mode }, function(on, focused, current)
            return on and focused == index or not on and current == entry.id
        end)
        nodes[index] = M.bind(rect {
            width = SIZE,
            height = SIZE,
            margin = { left = OPEN_WIDTH + GAP + (index - 1) * SLOT },
            visible = shown,
            children = {
                M.bind(rect {
                    hover = hovered,
                    width = SIZE,
                    height = SIZE,
                    radius = SIZE / 2,
                    background = computed({ hovered, selected }, function(over, active)
                        return over and theme.ACCENT_LIGHT or active and theme.ACCENT_SUBTLE or theme.CLEAR
                    end),
                    on_click = function()
                        if open:get() then
                            choose(entry.id)
                        end
                    end,
                    children = { glyph(entry.icon, util.choose(selected, theme.FG, theme.DIM), theme.icon.lg, { align = "center", align_v = "center" }) },
                }, {
                    opacity = function(progress)
                        return reveal(index, progress)
                    end,
                    scale = function(progress)
                        return 0.9 + 0.1 * reveal(index, progress)
                    end,
                }, { background = theme.animation_fast_ms }),
            },
        }, {
            translate = function(progress)
                return { x = offset(index, progress) }
            end,
        })
    end
    return nodes
end

return M

-- Value-filled track. A drag sets the value anywhere, the wheel steps it, and `on_commit` fires once
-- per drag or notch.
--
-- `pending` holds the dragged value locally, sparing a Supervisor round trip per pixel. It stays
-- until the snapshot carries it, because clearing on release flashes new, old, new. One `on_change`
-- per signal clears active holds, with a one-second timer for a write that another writer or a clamp
-- never lands. `state()` fixes its type as numeric, so `-1` means nothing held.
local util = require("lib.util")
local theme = require("config.theme")

---@class SliderOpts
---@field name string The `state()` name for the held drag. Unique per slider.
---@field signal Signal|Capability<any> The capability or state the value is read from.
---@field read fun(payload: any): number? The value, `0` to `max`, off one payload; `nil` ignores drag and wheel.
---@field on_commit fun(value: number) Called once per drag, on release, and once per wheel step.
---@field max? number The full track's value. Default `1`.
---@field steps? number How many positions the track has across `0` to `max`. A drag lands on the nearest one and a wheel notch moves one. Default `20 * max`, 5% steps; `0` is continuous.
---@field split_at? number The value past which the fill takes `headroom_color`. Default `max`.
---@field origin? number Bipolar: the fill runs from this value to the current one, so the origin reads as neutral, and `marker` sits here. Ignores `split_at` and `headroom_color`.
---@field headroom_color? Color|Bound The fill past `split_at`. Default `theme.RED`.
---@field marker? boolean A 1px line at `split_at`.
---@field color? Color|Bound The fill. Default accent.
---@field fill_visible? Signal<boolean> Fades the fill while keeping the track and input.
---@field width? Length|Bound
---@field height? integer|Bound
---@field radius? integer|Bound
---@field align_v? Align
---@field background? Color|Bound The ground under the fill. Default `theme.SURFACE`.
---@field border_width? integer
---@field border_color? Color|Bound
---@field animate? RectAnimations|Bound Eases the track's own properties; the fill follows the value and is not eased.
---@field hover? Signal
---@field geometry? Signal The track's measured rect, for a layout that makes room for it.
---@field pending? StateSignal<number> The held value, `-1` when none. Default `state(name)`.
---@field dragging? StateSignal<boolean> True while a drag is held. Default `state(name .. "_dragging")`.
---@field visible? boolean|Bound
---@field on_click? fun(rect: Rect, button: "left"|"right"|"middle") The left click still lands after the drag ends.
---@field accessible_name? string|Bound Makes the track keyboard focusable under this spoken name; Left and Down step down, Right and Up step up, as one wheel notch each.
---@field label? fun(ground: Color|Bound): Node Built on the track and again inside each bar, which clips its copy, so ink contrasts with the ground under each pixel. Give it `width = "fill"`; each copy fills a control-wide box.

local function clamp(value, max)
    return math.max(0, math.min(max, value))
end

-- Snap to the nearest `steps` position, so a 79% drag commits 80%.
local function quantize(value, steps, max)
    if steps <= 0 then
        return clamp(value, max)
    end
    return clamp(math.floor(value / max * steps + 0.5) * max / steps, max)
end

local function value_of(read, payload, max)
    local ok, value = pcall(read, payload)
    if payload ~= nil and ok and type(value) == "number" then
        return clamp(value, max)
    end
end

local KEY_STEPS = { Left = -1, Down = -1, Right = 1, Up = 1 }

-- Per name for wheel remainder and active hold timer; one shared `on_change` per signal so dynamic
-- names (such as ephemeral PipeWire stream ids) never leak permanent capability handlers or closures.
local per_name = {}
local by_signal = setmetatable({}, { __mode = "k" })

local function clear_hold(entry, active, name, pending)
    if entry.timer then
        entry.timer:cancel()
        entry.timer = nil
    end
    if active then
        active[name] = nil
    end
    pending:set(-1)
end

local function signal_active(signal)
    local active = by_signal[signal]
    if active then
        return active
    end
    active = {}
    by_signal[signal] = active
    signal:on_change(function(current, previous)
        for name, held_item in pairs(active) do
            local held = held_item.pending:get()
            if held_item.dragging:get() or held < 0 then
                if held < 0 then
                    active[name] = nil
                end
            else
                -- Landed, or another writer moved away from `held`; our own writes move toward it.
                local now = value_of(held_item.read, current, held_item.max)
                local before = value_of(held_item.read, previous, held_item.max)
                if now ~= nil and before ~= nil then
                    local off = math.abs(now - held)
                    local was = math.abs(before - held)
                    if off <= held_item.tolerance or off > was + held_item.tolerance then
                        clear_hold(held_item.entry, active, name, held_item.pending)
                    end
                end
            end
        end
    end)
    return active
end

---@param opts SliderOpts
return function(opts)
    local pending = opts.pending or state(opts.name, -1)
    local dragging = opts.dragging or state(opts.name .. "_dragging", false)
    local max = opts.max or 1
    local steps = opts.steps or (20 * max)
    -- Continuous: half a displayed percent.
    local tolerance = (steps > 0 and 0.5 / steps or 0.005) * max
    local active = opts.signal.on_change and signal_active(opts.signal) or nil

    local entry = per_name[opts.name]
    if not entry then
        entry = { rest = 0 }
        per_name[opts.name] = entry
    end

    -- A held value outlives a missed push by a second, unless a drag takes over.
    local function release_later()
        if entry.timer then
            entry.timer:cancel()
        end
        entry.timer = timer(1000, function()
            entry.timer = nil
            if not dragging:get() then
                clear_hold(entry, active, opts.name, pending)
            end
        end)
    end
    -- A reload clears the timer but keeps the named value.
    if entry.timer == nil and pending:get() >= 0 and not dragging:get() then
        release_later()
    end

    local function hold(value)
        if not active then
            clear_hold(entry, nil, opts.name, pending)
            return
        end
        pending:set(value)
        active[opts.name] = {
            entry = entry,
            pending = pending,
            dragging = dragging,
            read = opts.read,
            max = max,
            tolerance = tolerance,
        }
        release_later()
    end

    -- `whole` positions up or down from the held or reported value.
    local function step(whole)
        local current = value_of(opts.read, opts.signal:get(), max)
        if whole == 0 or current == nil then
            return
        end
        local held = pending:get()
        current = held >= 0 and held or current
        -- Snap first: a 79% value from another mixer steps to 80% then 85%, not 84%.
        local next_value = quantize(quantize(current, steps, max) + whole * max / steps, steps, max)
        hold(next_value)
        opts.on_commit(next_value)
    end

    local fill = computed({ opts.signal, pending }, function(payload, held)
        if held >= 0 then
            return held
        end
        return value_of(opts.read, payload, max) or 0
    end, 0)

    local fill_opacity = opts.fill_visible and util.choose(opts.fill_visible, 1, 0)
    local fill_animate = fill_opacity and { opacity = { duration = theme.animation_ms, easing = "out_cubic" } }

    -- `%d` raises on a float in Lua 5.4.
    local function percent(value)
        return string.format("%d%%", math.floor(value / max * 100 + 0.5))
    end
    -- The track's rounded clip cuts both bars, so a short fill follows its arc.
    local function bar(width, color)
        return rect {
            width = width,
            height = "fill",
            radius = opts.radius or theme.radius.sm,
            background = color,
            opacity = fill_opacity,
            animate = fill_animate,
            -- The bar cuts its label copy at its edge, so the ink colour flips there.
            -- ponytail: a square box clip, so ink overhangs a pill's rounded end by ~1.5px;
            -- `clip = "rounded"` is exact for an offscreen target per bar.
            clip = "box",
            -- A control-wide box placed from the left, so the copy lines up with the track's; the
            -- label alone would centre on the bar, since its `align_h` also places it.
            children = {
                opts.label and rect {
                    width = opts.width or "fill",
                    height = "fill",
                    animate = opts.animate and { width = opts.animate.width },
                    children = { opts.label(color) },
                } or nil,
            },
        }
    end
    local split = opts.origin or opts.split_at or max
    local track = opts.background or theme.SURFACE
    local children
    if opts.origin then
        -- A gap from the left edge to the nearer end, then the fill out to the farther one.
        children = {
            row {
                width = "fill",
                height = "fill",
                children = {
                    rect { width = fill:map(function(value) return percent(math.min(value, split)) end) },
                    bar(fill:map(function(value) return percent(math.abs(value - split)) end), opts.color or theme.ACCENT),
                },
            },
        }
    elseif opts.split_at ~= nil and opts.split_at < max then
        -- Headroom under the fill, drawn only past `split`: the fill's rounded end caps it.
        children = {
            bar(fill:map(function(value)
                return percent(value > split and value or 0)
            end), opts.headroom_color or theme.RED),
            bar(fill:map(function(value)
                return percent(math.min(value, split))
            end), opts.color or theme.ACCENT),
        }
    else
        children = {
            bar(fill:map(percent), opts.color or theme.ACCENT),
        }
    end
    if opts.marker then
        children[#children + 1] = row {
            width = "fill",
            height = "fill",
            children = {
                rect { width = percent(split) },
                rect { width = 1, height = "fill", background = theme.with_opacity(theme.FG, theme.opacity.medium) },
            },
        }
    end
    -- Under the bars, which cover it with their own copies.
    if opts.label then
        table.insert(children, 1, opts.label(track))
    end

    return rect {
        width = opts.width or "fill",
        height = opts.height or theme.slider_height,
        align_v = opts.align_v,
        radius = opts.radius or theme.radius.sm,
        clip = "rounded",
        background = track,
        border_width = opts.border_width,
        border_color = opts.border_color,
        animate = opts.animate,
        hover = opts.hover,
        geometry = opts.geometry,
        visible = opts.visible,
        on_click = opts.on_click,
        on_drag = function(rect, pointer, phase)
            if value_of(opts.read, opts.signal:get(), max) == nil then
                dragging:set(false)
                pending:set(-1)
                return
            end
            local value = quantize(pointer.x / rect.width * max, steps, max)
            if phase ~= "end" then
                dragging:set(true)
                pending:set(value)
                return
            end
            dragging:set(false)
            hold(value)
            opts.on_commit(value)
        end,
        on_wheel = function(_, notches)
            if steps <= 0 or value_of(opts.read, opts.signal:get(), max) == nil then
                return
            end
            -- Touchpad fractions accumulate, reset on reversal; 1e-4 rounds f32 0.9999... up.
            local total = (entry.rest * notches < 0 and 0 or entry.rest) + notches
            local whole = math.modf(total + (total < 0 and -1e-4 or 1e-4))
            entry.rest = total - whole
            step(whole)
        end,
        accessible_name = opts.accessible_name,
        on_key = opts.accessible_name and function(key)
            local direction = KEY_STEPS[key.name]
            if direction == nil or steps <= 0 then
                return false
            end
            step(direction)
            return true
        end or nil,
        children = children,
    }
end

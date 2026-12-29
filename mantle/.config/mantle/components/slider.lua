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
---@field name string The `state()` that holds the dragged value, `-1` when none. Unique per slider.
---@field signal Signal|Capability<any> The capability or state the value is read from.
---@field read fun(payload: any): number? The value, `0` to `max`, off one payload; `nil` ignores drag and wheel.
---@field on_commit fun(value: number) Called once per drag, on release, and once per wheel step.
---@field max? number The full track's value. Default `1`.
---@field steps? number How many positions the track has across `0` to `max`. A drag lands on the nearest one and a wheel notch moves one. Default `20 * max`, 5% steps; `0` is continuous.
---@field split_at? number The value a full track stands for. Default `max`. Past it a second fill in `headroom_color` grows from the left, and a drag goes on past the right end.
---@field thumb? boolean A dot at the value in place of a fill, for a level whose middle is neutral, such as balance.
---@field line? integer Draws the track this thick in the middle of `height`, which stays the drag target.
---@field headroom_color? Color|Bound The fill past `split_at`. Default `theme.PEACH`.
---@field color? Color|Bound The fill. Default accent.
---@field fill_visible? Signal<boolean> Fades the fill while keeping the track and input.
---@field width? Length|Bound
---@field height? integer|Bound
---@field radius? integer|Bound
---@field align_v? Align
---@field background? Color|Bound The ground under the fill. Default `theme.TRACK`.
---@field border_width? integer
---@field border_color? Color|Bound
---@field animate? RectAnimations|Bound Eases the track's own properties; the fill follows the value and is not eased.
---@field hover? Signal
---@field geometry? Signal The track's measured rect, for a layout that makes room for it.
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

-- What outlives a rebuilt slider, by name: the wheel's remainder and the hold's timer.
local per_name = {}
-- The check of each held slider, by signal then name. One `on_change` per signal, so a short-lived name
-- (a PipeWire stream id) leaves no handler behind.
local held_on = setmetatable({}, { __mode = "k" })

local function checks_of(signal)
    local checks = held_on[signal]
    if not checks then
        checks = {}
        held_on[signal] = checks
        signal:on_change(function(current, previous)
            for _, check in pairs(checks) do
                check(current, previous)
            end
        end)
    end
    return checks
end

---@param opts SliderOpts
return function(opts)
    local pending = state(opts.name, -1)
    local dragging = opts.dragging or state(opts.name .. "_dragging", false)
    local max = opts.max or 1
    local steps = opts.steps or (20 * max)
    -- Continuous: half a displayed percent.
    local tolerance = (steps > 0 and 0.5 / steps or 0.005) * max
    local checks = checks_of(opts.signal)

    local entry = per_name[opts.name]
    if not entry then
        entry = { rest = 0 }
        per_name[opts.name] = entry
    end

    local function stop_timer()
        if entry.timer then
            entry.timer:cancel()
            entry.timer = nil
        end
    end
    local function release()
        stop_timer()
        checks[opts.name] = nil
        pending:set(-1)
    end
    -- A held value outlives a missed push by a second, unless a drag takes over.
    local function release_later()
        stop_timer()
        entry.timer = timer(1000, function()
            entry.timer = nil
            if not dragging:get() then
                release()
            end
        end)
    end
    -- A reload clears the timer but keeps the named value.
    if entry.timer == nil and pending:get() >= 0 and not dragging:get() then
        release_later()
    end

    -- Lets go once a push lands on the held value, or another writer moves away from it; our own
    -- writes move toward it.
    local function check(current, previous)
        if dragging:get() then
            return
        end
        local held = pending:get()
        local now, before = value_of(opts.read, current, max), value_of(opts.read, previous, max)
        if now == nil or before == nil then
            return
        end
        local off, was = math.abs(now - held), math.abs(before - held)
        if off <= tolerance or off > was + tolerance then
            release()
        end
    end

    local function hold(value)
        pending:set(value)
        checks[opts.name] = check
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

    local full = opts.split_at or max
    local fill_opacity = opts.fill_visible and util.choose(opts.fill_visible, 1, 0)
    local fill_animate = fill_opacity and { opacity = { duration = theme.animation_ms, easing = "out_cubic" } }

    -- `%d` raises on a float in Lua 5.4.
    local function percent(value)
        return string.format("%d%%", math.floor(math.min(1, value / full) * 100 + 0.5))
    end
    -- The track's rounded clip cuts both bars, so a short fill follows its arc.
    local function bar(width, color)
        return rect {
            width = width,
            height = "fill",
            radius = opts.line and opts.line / 2 or opts.radius or theme.radius.sm,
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
    local track = opts.background or theme.TRACK
    local children = {}
    if not opts.thumb then
        children[1] = bar(fill:map(percent), opts.color or theme.ACCENT)
        if full < max then
            children[2] = bar(fill:map(function(value)
                return util.percent((value - full) / (max - full))
            end), opts.headroom_color or theme.PEACH)
        end
    end
    -- Under the bars, which cover it with their own copies.
    if opts.label then
        table.insert(children, 1, opts.label(track))
    end
    local line = opts.line
    if line then
        children = { rect {
            width = "fill", height = line, align_v = "center", radius = line / 2, clip = "rounded", background = track, children = children,
        } }
    end
    if opts.thumb then
        -- Its share is of the track less the dot, so the dot stops at both ends.
        children[#children + 1] = row {
            width = "fill",
            height = "fill",
            padding = { right = theme.spacing.lg },
            children = {
                rect { width = fill:map(percent) },
                rect {
                    width = theme.spacing.lg,
                    height = theme.spacing.lg,
                    align_v = "center",
                    radius = theme.spacing.lg / 2,
                    background = opts.color or theme.FG,
                },
            },
        }
    end

    return rect {
        width = opts.width or "fill",
        height = opts.height or theme.slider_height,
        align_v = opts.align_v,
        radius = opts.radius or theme.radius.sm,
        clip = not line and "rounded" or nil,
        background = not line and track or nil,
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
                release()
                return
            end
            local value = quantize(pointer.x / rect.width * full, steps, max)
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

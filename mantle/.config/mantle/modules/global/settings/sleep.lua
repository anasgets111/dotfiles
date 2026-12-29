-- What happens while nobody is there: one line of time per power source, with a marker for each stage.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local idle = require("lib.idle")
local asusd = require("lib.asusd")
local settings = require("lib.settings")
local cell = require("components.cell")
local glyph = require("components.glyph")
local toggle = require("components.toggle")
local segmented = require("components.segmented")
local parts = require("modules.global.settings.parts")
local menu = require("modules.global.settings.menu")

local PAGE = "sleep"
local function line(...) return parts.line(PAGE, ...) end

-- The stops of the timeline, in seconds, evenly spaced; the last is "Never".
local STOPS = { 30, 60, 120, 180, 300, 600, 900, 1800, 3600, 7200, 0 }
local MARKS = {
    lock = { name = "Lock", icon = icons.lock, verb = "locks" },
    dpms = { name = "Screen off", icon = icons.display, verb = "screen off" },
    suspend = { name = "Sleep", icon = icons.idle, verb = "sleeps" },
}
local ORDER = { "lock", "dpms", "suspend" }

local SIZE = theme.control.md
local INSET = theme.spacing.md
local TRACK_WIDTH = theme.modal_width - theme.settings_sidebar_width - 2 * theme.spacing.xl - 2 * INSET
local SPAN = TRACK_WIDTH - SIZE

-- Where a time sits between the stops, 0 to 1; one set by hand may lie between two.
local function place_of(sec)
    if sec <= 0 or sec > 7200 then return 1 end
    for index, stop in ipairs(STOPS) do
        if sec <= stop then
            local before = STOPS[index - 1]
            return before and (index - 2 + (sec - before) / (stop - before)) / (#STOPS - 1) or 0
        end
    end
    return 1
end

local function stop_at(place)
    return STOPS[math.max(1, math.min(#STOPS, math.floor(place * (#STOPS - 1) + 0.5) + 1))]
end

-- Moves neighbours apart until none are closer than their widths, keeping their order and staying in the box.
local function spread(items, low, high)
    table.sort(items, function(left, right)
        if left.x ~= right.x then return left.x < right.x end
        return left.rank < right.rank
    end)
    for _ = 1, 8 do
        for index, item in ipairs(items) do
            item.x = math.max(low + item.width / 2, math.min(high - item.width / 2, item.x))
            local after = items[index + 1]
            local over = after and item.x + (item.width + after.width) / 2 - after.x or 0
            if over > 0 then
                item.x, after.x = item.x - over / 2, after.x + over / 2
            end
        end
    end
end

-- The marker being moved, `{ profile, key, sec }`, else empty.
local dragged = state("settings_sleep_drag", {})
local moved, press_x = false, 0

local function times_of(settings, drag, profile)
    local times = settings[profile]
    return drag.profile == profile and util.with(times, drag.key, drag.sec) or times
end

-- `{ [key] = { x, sec, words } }`: the centre of a marker and of its words, in px. Close ones move apart until
-- their words fit side by side; those of `held`, the one being moved, are drawn larger.
local function layout(times, held)
    local marks, out = {}, {}
    for rank, key in ipairs(ORDER) do
        local words = idle.words(times[key])
        -- ponytail: text has no width before it is drawn; the face averages about half its size.
        local size = key == held and theme.font.md or theme.font.xs
        local widest = math.max(#MARKS[key].name * theme.font.xs, #words * size) * 0.5
        marks[rank] = {
            key = key,
            rank = rank,
            x = SIZE / 2 + place_of(times[key]) * SPAN,
            width = math.max(SIZE + theme.spacing.xs, widest + theme.spacing.sm),
        }
        out[key] = { sec = times[key], words = words }
    end
    spread(marks, 0, TRACK_WIDTH)
    for _, mark in ipairs(marks) do out[mark.key].x = mark.x end
    return out
end

-- The page's title says why when they are not in use.
local active = computed({ idle.enabled, idle.manual }, function(on, manual) return on and not manual end)
local FADED = 0.4
-- A marker's colour toward its lane's own while not in use. Opaque, so the track does not show through.
local function ink(colour, current, on)
    if on then return colour end
    local ground = current and theme.mix(theme.BG, theme.ACCENT, theme.opacity.light)
        or theme.mix(theme.BG, theme.INACTIVE, 0.6)
    return theme.mix(ground, colour, FADED)
end

local function marker(profile, key, places, current)
    local mark = MARKS[key]
    local here = places:map(function(all) return all[key] end)
    local box = geometry("settings-lane-" .. profile)
    local grabbed = dragged:map(function(drag) return drag.profile == profile and drag.key == key end)
    local never = here:map(function(at) return at.sec <= 0 end)
    local hovered = hover("settings-marker-" .. profile .. "-" .. key)

    local function step(by)
        local at = place_of(here:get().sec) * (#STOPS - 1)
        local index = by > 0 and math.floor(at) + 1 or math.ceil(at) - 1
        idle.set_time(profile, key, stop_at(index / (#STOPS - 1)))
    end

    return {
        rect {
            id = key,
            width = SIZE,
            height = SIZE,
            radius = SIZE / 2,
            margin = here:map(function(at) return { left = at.x - SIZE / 2 } end),
            background = computed({ current, never, active }, function(now, off, on)
                return ink((off or not now) and theme.mix(theme.BG, theme.DIM, off and 0.3 or 0.5) or theme.FG, now, on)
            end),
            hover = hovered,
            -- Not a ring, which is the keyboard's.
            scale = computed({ hovered, grabbed }, function(hot, held) return (hot or held) and 1.12 or 1 end),
            ring = computed({ current, active }, function(now, on)
                return { width = theme.border_width_medium, color = ink(theme.BG, now, on), offset = 0 }
            end),
            z = util.choose(grabbed, 1, 0),
            cursor = util.choose(grabbed, "grabbing", "grab"),
            animate = { margin = { duration = theme.motion.hover, easing = "out_cubic" }, background = theme.motion.hover, scale = theme.motion.hover },
            accessible_name = here:map(function(at) return mark.name .. ", " .. at.words end),
            on_key = function(event)
                if menu.key(event.name) then return true end
                local by = ({ Left = -1, Right = 1 })[event.name]
                if by then step(by) end
                return by ~= nil
            end,
            on_drag = function(rect, pointer, phase)
                local x = rect.x + pointer.x
                if phase == "start" then
                    moved, press_x = false, x
                    return
                end
                moved = moved or math.abs(x - press_x) > theme.spacing.xs
                if not moved then return end
                if phase == "end" then
                    local drag = dragged:get()
                    if drag.key then idle.set_time(profile, key, drag.sec) end
                    dragged:set({})
                    return
                end
                menu.close()
                dragged:set({
                    profile = profile,
                    key = key,
                    sec = stop_at((x - box:get().x - SIZE / 2) / SPAN),
                })
            end,
            on_click = function(rect, button)
                util.clicked()
                if button ~= "left" or moved then return end
                local sec = here:get().sec
                -- Clear of the words under it too.
                local out = theme.spacing.md
                menu.open({ x = rect.x - out, y = rect.y, width = rect.width + 2 * out, height = rect.height }, {
                    title = mark.name .. " after",
                    options = STOPS,
                    format = idle.words,
                    value = sec,
                    on_select = function(value) idle.set_time(profile, key, value) end,
                })
            end,
            children = { glyph(mark.icon, computed({ current, never, active }, function(now, off, on)
                return ink(now and not off and theme.BG or off and theme.DIM or theme.FG, now, on)
            end), theme.icon.md, { align = "center", align_v = "center" }) },
        },
        column {
            id = key .. "-label",
            margin = here:map(function(at)
                return { top = SIZE + theme.border_width_medium, left = at.x - theme.tile_tall / 2 }
            end),
            width = theme.tile_tall,
            hittable = false,
            animate = { margin = { duration = theme.motion.hover, easing = "out_cubic" } },
            children = {
                cell(mark.name, theme.DIM, theme.font.xs, { width = "fill", align = "center" }),
                cell(here:map(function(at) return at.words end), util.choose(grabbed, theme.FG, theme.DIM),
                    util.choose(grabbed, theme.font.md, theme.font.xs), {
                        width = "fill", align = "center", bold = grabbed, animate = { font_size = theme.motion.hover },
                    }),
            },
        },
    }
end

-- ## Power mode
-- asusd keeps one mode per power source; without it there is one for both, on the source in use.
local modes = computed({ asusd.state, mantle.power }, function(asus, power)
    return asus and asus.profiles or power.profiles or {}
end, {})

local function mode_switch(profile, current)
    local value = computed({ asusd.state, mantle.power }, function(asus, power)
        if asus then return profile == "ac" and asus.profile_ac or asus.profile_battery end
        return power.active_profile
    end)
    return row {
        spacing = theme.spacing.sm,
        align_v = "center",
        visible = computed({ modes, asusd.available, current }, function(names, asus, now)
            return #names > 0 and (asus or now)
        end),
        children = {
            cell("Power mode", theme.DIM, theme.font.sm, { align_v = "center" }),
            segmented {
                slot = "settings-mode-" .. profile,
                options = modes,
                value = value,
                format = util.humanize,
                background = theme.WELL,
                -- Room for "Performance" in each share.
                width = modes:map(function(names)
                    return math.max(1, math.min(#names * theme.control.lg * 2.6, theme.modal_width * 0.45))
                end),
                on_select = function(name)
                    if asusd.state:get() then
                        asusd.set_profile(name, profile == "battery", current:get())
                    else
                        mantle.power:set_profile(name)
                    end
                end,
            },
        },
    }
end

local has_battery = mantle.battery:map(function(battery) return battery.present end, false)

local function lane(profile, name)
    local current = util.is(idle.active_profile, profile)
    local places = computed({ idle.settings, dragged }, function(settings, drag)
        return layout(times_of(settings, drag, profile), drag.profile == profile and drag.key)
    end)
    local children = { rect {
        width = "fill",
        height = theme.meter_height,
        margin = { top = (SIZE - theme.meter_height) / 2, left = SIZE / 2, right = SIZE / 2 },
        radius = theme.meter_height / 2,
        background = theme.WELL,
        opacity = util.choose(active, 1, FADED),
        animate = { opacity = theme.motion.hover },
    } }
    for _, key in ipairs(ORDER) do children = util.concat(children, marker(profile, key, places, current)) end
    return column {
        width = "fill",
        padding = { left = INSET, right = INSET, top = theme.spacing.sm + theme.spacing.xs, bottom = theme.spacing.xs },
        spacing = theme.spacing.md,
        radius = theme.radius.md,
        background = util.choose(current, theme.ACCENT_LIGHT, theme.FILL),
        visible = profile == "ac" or has_battery,
        children = {
            row {
                width = "fill",
                height = theme.control.md,
                spacing = theme.spacing.sm,
                align_v = "center",
                children = {
                    cell(profile == "ac" and util.choose(has_battery, name, "When nobody is here") or name, theme.FG, theme.font.sm,
                        { bold = true, align_v = "center" }),
                    cell("now", theme.ACCENT, theme.font.xs, { bold = true, align_v = "center",
                        visible = computed({ current, has_battery }, function(now, battery) return now and battery end) }),
                    rect { width = "fill" },
                    mode_switch(profile, current),
                },
            },
            rect {
                width = "fill",
                height = SIZE + 3 * theme.section_header_height * 0.75 // 1,
                geometry = geometry("settings-lane-" .. profile),
                hittable = active,
                children = children,
            },
        },
    }
end

-- ## The state in words
local function plan_words(plan, with_sleep)
    local words = {}
    for _, entry in ipairs(plan.list) do
        if with_sleep or entry.key ~= "suspend" then
            words[#words + 1] = MARKS[entry.key].verb .. " after " .. idle.words(entry.at)
        end
    end
    return table.concat(words, ", ")
end

-- This shell's own reasons, as they read after "by".
local HOLDERS = {
    camera = "the camera",
    microphone = "the microphone",
    ["screen capture"] = "screen sharing",
    ["screen recording"] = "a recording"
}

local function capital(text) return (text:gsub("^%l", string.upper)) end

-- `{ title, detail, live }`.
local words = computed(
    { idle.settings, idle.schedule, idle.arming, idle.manual, idle.reasons, idle.inhibited, idle.stale },
    function(settings, plan, arming, manual, reasons, held, stale)
        if manual then
            return { "Always awake", settings.enabled and "The times below wait until you turn this off" or
            "Until you turn this off", "Always awake" }
        elseif held or stale then
            local more = #reasons - 1
            local title = reasons[1] and
                "Kept awake by " ..
                (HOLDERS[reasons[1]] or reasons[1]) .. (more > 0 and string.format(" and %d more", more) or "")
                or held and "Kept awake by an app" or "Kept awake"
            local after = plan_words(plan, true)
            local detail = not settings.enabled and "Without it: never sleeps by itself"
                or "Without it: " .. (after ~= "" and after or "stays on")
            if not reasons[1] then
                detail = held and "It did not say which one it is" or
                    "An app asked for it. Checking again when you stop typing"
            end
            return { title, detail, "Kept awake" }
        elseif not settings.enabled then
            return { "Never sleeps by itself", "Locking and screen off are off too, so the times below are not used",
                "Never sleeps" }
        end
        -- The title says when it sleeps.
        local after, sleep = plan_words(plan, false), nil
        for _, entry in ipairs(plan.list) do
            if entry.key == "suspend" then sleep = "Sleeps after " .. idle.words(entry.at) end
        end
        local title = sleep or "Never sleeps"
        local next_up = util.find(plan.list, function(entry) return entry.key == arming.key end)
        local detail = after ~= "" and capital(after) or sleep and "The screen stays on until then" or
            "Stays on until you say so"
        if next_up then
            detail = string.format("%s in %s", capital(MARKS[next_up.key].verb), idle.clock(arming.left))
        end
        return { title, detail, title }
    end, { "", "", "" })

-- ## Battery
local LIMITS = { 60, 80, 100 }
local limit = computed({ asusd.state, mantle.battery }, function(asus, battery)
    if asus then return asus.charge_end end
    local threshold = battery.charge_threshold
    return threshold and threshold.supported and (threshold.enabled and threshold["end"] or 100) or 0
end, 0)
local has_limit = limit:map(function(percent) return percent > 0 end)

local limit_switch = segmented {
    slot = "settings-charge-limit",
    -- UPower only switches its own limit on and off; one set elsewhere, such as 75, joins the bar.
    options = computed({ asusd.state, mantle.battery, limit }, function(asus, battery, now)
        local threshold = battery.charge_threshold
        local options = asus and { table.unpack(LIMITS) } or { threshold and threshold["end"] or 80, 100 }
        if not util.find(options, function(value) return value == now end) then
            options[#options + 1] = now
            table.sort(options)
        end
        return options
    end, LIMITS),
    value = limit,
    format = function(percent) return percent == 100 and "Full" or percent .. "%" end,
    width = parts.CONTROL,
    on_select = function(percent)
        if asusd.state:get() then
            asusd.set_charge_end(percent)
        else
            mantle.battery:enable_charge_threshold(percent < 100)
        end
    end,
}

local function flag(key)
    return toggle(idle.settings:map(function(settings) return settings[key] end),
        function(on) idle.write({ [key] = on }) end, "settings-" .. key)
end

local lanes = column {
    width = "fill",
    margin = { top = theme.spacing.md, bottom = theme.spacing.md },
    spacing = theme.spacing.sm,
    children = {
        lane("ac", "Plugged in"),
        lane("battery", "On battery"),
    },
}
-- One entry for the switch inside the lanes.
settings.add(PAGE, "Power mode", "performance, quiet, balanced")

return {
    node = parts.page(PAGE, {
        title = words:map(function(held) return held[1] end),
        detail = words:map(function(held) return held[2] end),
    }, {
        parts.pair(
            line("Always keep awake",
                toggle(idle.manual, function(on) idle.write({ always_awake = on }) end, "settings-awake"),
                { words = "stay awake, caffeine" }),
            line("Lock and sleep when I'm away", flag("enabled"), { words = "idle, timeout, suspend, screen off" })),
        parts.lit("Power mode", lanes),
        parts.pair(
            line("Awake while recording or on a call", flag("privacy_auto_inhibit"),
                { words = "camera, microphone, call" }),
            -- A video's hold is the engine's to honour: no threshold here fires during one.
            line("Screen on while an app blocks sleep", flag("sleep_holds_keep_awake"),
                { words = "inhibit, awake when an app asks" })),
        parts.section("Battery", { visible = has_limit }),
        line("Charge limit", limit_switch, {
            words = "battery",
            visible = has_limit,
            needs = function() return not has_limit:get() and "This PC has no charge limit" or nil end,
        }),
    }),
    live = words:map(function(held) return held[3] end),
}

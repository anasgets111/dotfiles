-- The clock panel's weather: what the chosen day brings in words, its temperature as a curve over the hours that
-- bring trouble, with the rain under it, five values for the day or the hour under the pointer, and ten days to
-- choose from.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local weather = require("lib.weather")
local store = require("lib.store")
local forecast = require("lib.forecast")
local ui = require("lib.notification_state")
local cell = require("components.cell")
local glyph = require("components.glyph")
local action_button = require("components.action_button")
local panel_action_icon = require("components.panel_action_icon")
local panel_empty_state = require("components.panel_empty_state")
local clock_header = require("modules.bar.panels.clock_header")

local INK = {
    weather_sunny = theme.YELLOW,
    weather_rain = theme.BLUE,
    weather_snow = theme.BLUE,
    weather_storm = theme.PEACH,
}
local function ink(code) return INK[weather.info(code).glyph] or theme.DIM end

-- Rain has its own curve, so its hours are not shaded.
local RISKS = {
    dust = { name = "Dust", glyph = icons.weather_dust, ink = theme.PEACH },
    wind = { name = "Strong wind", glyph = icons.weather_wind, ink = theme.PEACH },
    air = { name = "Bad air", glyph = icons.bad_air, ink = theme.PEACH },
    fog = { name = "Fog", glyph = icons.weather_fog, ink = theme.DIM },
}

local function degrees(value) return string.format("%d°", math.floor((value or 0) + 0.5)) end
local function whole(value) return math.floor((value or 0) + 0.5) end

-- ## The day on show
local DAYS = 10
-- Once an hour, since the curve starts at the hour that runs.
local hour = util.minute:map(function(minute) return minute * 60 - os.date("*t", minute * 60).min * 60 end)

local flags = computed({ weather.hourly, weather.air }, forecast.flags)
local week = computed({ weather.daily, util.today, flags }, function(daily, noon, flagged)
    local first = weather.today_index(daily, noon)
    local out = { days = {}, low = 0, high = 1 }
    if not first then return out end
    local low, high = math.huge, -math.huge
    for index = first, math.min(#daily.time, first + DAYS - 1) do
        -- The last day can come without its numbers.
        if not (daily.temperature_2m_min[index] and daily.temperature_2m_max[index]) then break end
        local day = {
            index = index,
            name = index == first and "Today" or weather.weekday(daily.time[index]),
            code = math.floor(daily.weathercode[index] or -1),
            low = daily.temperature_2m_min[index],
            high = daily.temperature_2m_max[index],
            flag = RISKS[flagged[daily.time[index]]],
        }
        low, high = math.min(low, day.low), math.max(high, day.high)
        out.days[#out.days + 1] = day
    end
    if #out.days == 0 then return out end
    -- The same scale for every day, so they compare.
    out.low, out.high = low, math.max(low + 1, high)
    return out
end)

local function snows(code) return weather.info(code).glyph == "weather_snow" end

local function outlook(offset)
    return computed({ weather.hourly, weather.daily, weather.air, hour, offset, week, flags, store.clock_24h },
        function(hourly, daily, air, now, offset, all, flagged, full)
            local line = forecast.hours(hourly, daily, air, now, offset)
            local day = { table.unpack(line, forecast.OVERRUN + 1, #line - forecast.OVERRUN) }
            if #day == 0 then
                return {
                    now = now,
                    offset = offset,
                    full = full,
                    line = {},
                    day = {},
                    risks = {},
                    headline = "No forecast for this day",
                    advice = ""
                }
            end
            local risks = forecast.risks(day)
            local worst = forecast.worst(risks, day)
            local next_wet
            for index = #all.days, 2, -1 do
                if all.days[index].code > 50 then next_wet = { offset = index - 1, code = all.days[index].code } end
            end
            local clothes = forecast.clothes(day, offset, full)
            return {
                now = now,
                offset = offset,
                full = full,
                line = line,
                day = day,
                low = all.low,
                high = all.high,
                risks = util.filter(risks, function(risk) return risk.kind ~= "wet" end),
                worst = worst and RISKS[worst.kind] and worst or nil,
                headline = forecast.headline(day, now, offset, snows, next_wet, full),
                -- A long first half leaves no room; the day's own icon says it too.
                advice = offset == 0 and #clothes <= 24 and clothes .. forecast.ahead(flagged, now) or clothes,
            }
        end)
end
local shown = outlook(ui.weather_day)
local today = outlook(state("weather_today", 0))

---@param risk ForecastRisk|false|nil
local function title(now, risk)
    return risk and forecast.warning(RISKS[risk.kind].name, risk, now.day, now.now, now.offset, now.full) or now
        .headline
end

-- What the bar's icon warns of: dust, wind or bad air that is here or starts within three hours. Fog has the
-- weather's own icon once it comes.
local AHEAD = 3
local soon = computed({ weather.status, today }, function(status, now)
    return (status == "ok" or status == "old") and util.find(now.risks, function(risk)
        return risk.kind ~= "fog" and risk.from <= 1 + AHEAD
    end) or false
end, false)

-- ## The curve
local OUT = theme.spacing.lg
local WIDTH = theme.notification_panel_width - OUT * 2
local HEIGHT = theme.weather_curve_height
-- The names of the shaded hours stand under the line.
local FLOOR, RISE = HEIGHT * 66 / 96, HEIGHT * 42 / 96
local SLOTS = 8
local SLOT = WIDTH / SLOTS

-- From the content's left edge; the middle of the `index`th hour, from 0.
local function x_of(index) return (index + 0.5) / 24 * WIDTH end
local function y_of(now, temperature) return FLOOR - (temperature - now.low) / (now.high - now.low) * RISE end

-- Every day has the same commands, so one turns into the next.
local function curve(now, closed)
    local commands = {}
    for index, item in ipairs(now.line) do
        commands[index] = {
            op = index == 1 and "M" or "L",
            points = { OUT + x_of(index - 1 - forecast.OVERRUN), y_of(now, item.temperature) },
        }
    end
    if closed and #commands > 0 then
        commands[#commands + 1] = { op = "L", points = { OUT + x_of(23 + forecast.OVERRUN), HEIGHT } }
        commands[#commands + 1] = { op = "L", points = { OUT + x_of(-forecast.OVERRUN), HEIGHT } }
        commands[#commands + 1] = { op = "Z", points = {} }
    end
    return commands
end

-- A dry hour lies this far below the box, where its hairline is cut.
local EDGE = 3
local function rain(now)
    local points = {}
    for index, item in ipairs(now.line) do
        points[index] = { OUT + x_of(index - 1 - forecast.OVERRUN),
            item.rain >= forecast.POSSIBLE and HEIGHT - item.rain / 100 * HEIGHT * 0.6 or HEIGHT + EDGE }
    end
    if #points == 0 then return {} end
    local commands = { { op = "M", points = { points[1][1], HEIGHT + EDGE } } }
    for index = 2, #points do
        local from, to = points[index - 1], points[index]
        commands[index] = { op = "Q", points = { from[1], from[2], (from[1] + to[1]) / 2, (from[2] + to[2]) / 2 } }
    end
    commands[#commands + 1] = { op = "L", points = { points[#points][1], HEIGHT + EDGE } }
    commands[#commands + 1] = { op = "Z", points = {} }
    return commands
end

-- Cold to warm by height.
local HEAT = {
    gradient = "linear",
    stops = {
        { (FLOOR - RISE) / HEIGHT, theme.PEACH }, { (FLOOR - RISE / 2) / HEIGHT, theme.YELLOW }, { FLOOR / HEIGHT, theme.BLUE },
    }
}
local MORPH = { commands = theme.motion.resize }

local at = pointer("weather-curve")
-- The hour under the pointer, 1 to 24.
local read = computed({ at, shown }, function(point, now)
    return point and #now.day == 24 and math.max(1, math.min(24, math.floor((point.x - OUT) / WIDTH * 24) + 1)) or 0
end)
local reading = read:map(function(index) return index > 0 end)
-- The one the pointer is in, else the day's worst.
local named = computed({ shown, read }, function(now, index)
    return util.find(now.risks, function(risk) return index >= risk.from and index <= risk.to end) or now.worst or false
end)

-- Whether the hour under the pointer is this close to a slot's, whose own words then give way.
local function clear_of(index, hours)
    return read:map(function(at_hour) return at_hour == 0 or math.abs(index * 3 - 1 - at_hour) > hours end)
end

local function each_slot(make)
    local out = {}
    for index = 1, SLOTS do
        out[index] = make(shown:map(function(now) return now.day[index * 3 - 1] or false end), index)
    end
    return out
end

local DOT = theme.spacing.sm
local LABEL = theme.line_height(theme.font.xs)
local function spot(index)
    return computed({ index, shown }, function(place, now)
        local item = now.day[place]
        return item and { x = x_of(place - 1), y = y_of(now, item.temperature) } or { x = 0, y = 0 }
    end)
end
local function marker(index, visible, tail)
    local point = spot(index)
    return rect {
        width = DOT,
        -- Ends over the name of a shaded hour.
        height = tail and point:map(function(at_hour)
            return math.max(DOT, HEIGHT - at_hour.y - LABEL - theme.spacing.xs)
        end) or DOT,
        visible = visible,
        translate = point:map(function(at_hour) return { x = at_hour.x - DOT / 2, y = at_hour.y - DOT / 2 } end),
        children = {
            rect { width = DOT, height = DOT, radius = DOT / 2, background = theme.FG },
            tail and rect { width = theme.border_width_medium, height = "fill", align_h = "center",
                background = { gradient = "linear", stops = { { 0, theme.FG }, { 1, theme.with_opacity(theme.FG, 0) } } } } or nil,
        },
    }
end

local above = theme.control.xs + theme.border_width_medium
-- The temperature over the marker, at any hour.
local exact = rect {
    width = SLOT,
    visible = reading,
    translate = spot(read):map(function(at_hour) return { x = at_hour.x - SLOT / 2, y = at_hour.y - above } end),
    children = { cell(computed({ shown, read }, function(now, index)
        return now.day[index] and degrees(now.day[index].temperature) or ""
    end), theme.FG, theme.font.sm, { bold = true, width = "fill", align = "center" }) },
}

local function shade(risk, now)
    local look = RISKS[risk.kind]
    local width = (risk.to - risk.from + 1) / 24 * WIDTH
    local hot = read:map(function(index) return index >= risk.from and index <= risk.to end)
    local tint = risk.kind == "fog" and theme.FG or look.ink
    return rect {
        id = string.format("risk-%d-%s-%d", now.offset, risk.kind, risk.from),
        width = width,
        height = "fill",
        radius = theme.radius.sm,
        translate = { x = (risk.from - 1) / 24 * WIDTH, y = 0 },
        background = util.choose(hot, theme.with_opacity(look.ink, 0.26), theme.with_opacity(look.ink, 0.12)),
        opacity = 1,
        animate = {
            background = theme.motion.hover,
            opacity = { duration = theme.motion.resize.duration, from = 0 },
            exit = { duration = theme.motion.tooltip_close, opacity = 0 },
        },
        children = {
            -- A short one has no room for its name.
            width > #look.name * theme.font.xs * 0.6 and
            cell(look.name, tint, theme.font.xs, { bold = true, width = "fill", align = "center", align_v = "end" })
            or glyph(look.glyph, tint, theme.icon.sm,
                { align = "center", align_v = "end", font_variations = theme.symbol_axes.filled }),
        },
    }
end

local chart = rect {
    width = "fill",
    height = HEIGHT,
    margin = { top = theme.spacing.sm },
    children = util.concat({
        rect {
            width = "fill",
            height = "fill",
            children = shown:map(function(now)
                return util.map(now.risks, function(risk) return shade(risk, now) end)
            end),
        },
        rect {
            width = WIDTH + OUT * 2,
            height = HEIGHT,
            margin = { left = -OUT, right = -OUT },
            clip = "box",
            children = {
                rect {
                    width = "fill",
                    height = "fill",
                    mask = { gradient = "linear", stops = { { 0, "#0000004d" }, { 1, "#00000000" } } },
                    children = { path { width = "fill", height = "fill", fill = HEAT, animate = MORPH,
                        commands = shown:map(function(now) return curve(now, true) end) } },
                },
                path { width = "fill", height = "fill", fill = theme.with_opacity(theme.BLUE, 0.55), animate = MORPH,
                    commands = shown:map(rain) },
                path { width = "fill", height = "fill", stroke = HEAT, stroke_width = theme.border_width_medium,
                    stroke_join = "round", animate = MORPH, commands = shown:map(function(now) return curve(now) end) },
            },
        },
    }, util.concat(each_slot(function(item, index)
        return rect {
            width = SLOT,
            height = HEIGHT,
            translate = { x = (index - 1) * SLOT, y = 0 },
            children = {
                rect {
                    width = "fill",
                    translate = computed({ item, shown }, function(now, day)
                        return {
                            x = 0,
                            y = now and y_of(day, now.temperature) - above or 0
                        }
                    end),
                    animate = { translate = theme.motion.resize },
                    children = { cell(item:map(function(now) return now and degrees(now.temperature) or "" end), theme.FG,
                        theme.font.sm, { bold = true, width = "fill", align = "center", visible = clear_of(index, 1) }) },
                },
                -- A shaded hour has its name there.
                cell(computed({ item, shown }, function(now, day)
                    local taken = util.find(day.risks, function(risk)
                        return index * 3 >= risk.from and index * 3 - 2 <= risk.to
                    end)
                    return now and not taken and now.rain >= forecast.POSSIBLE and whole(now.rain) .. "%" or ""
                end), theme.FG, theme.font.xs, { bold = true, width = "fill", align = "center", align_v = "end" }),
            },
        }
    end), {
        -- Where today starts: now.
        marker(shown:map(function() return 1 end), computed({ shown, reading }, function(now, on)
            return now.offset == 0 and #now.day > 0 and not on
        end)),
        marker(read, reading, true),
        exact,
    })),
}

local axis = row {
    width = "fill",
    padding = { top = theme.spacing.xs },
    homogeneous = true,
    children = each_slot(function(item, index)
        return column { width = "fill", children = {
            glyph(item:map(function(now) return now and weather.glyph(now.code, now.night) or "" end),
                item:map(function(now) return now and ink(now.code) or theme.DIM end), theme.icon.lg,
                { align = "center", font_variations = theme.symbol_axes.filled }),
            -- Clear under the pill, not hidden: the axis takes its height from this line.
            cell(computed({ item, store.clock_24h }, function(now, full)
                    return now and forecast.clock(now.hour, full) or ""
                end),
                util.choose(clear_of(index, 2), theme.DIM, theme.with_opacity(theme.DIM, 0)), theme.font.xs,
                { align = "center" }),
        } }
    end),
}
local PILL = theme.spacing.xl * 2
local pill = rect {
    width = PILL,
    height = LABEL,
    radius = LABEL / 2,
    align_v = "end",
    visible = reading,
    background = theme.FILL_HOVER,
    translate = read:map(function(index)
        return { x = math.max(-theme.spacing.sm, math.min(WIDTH - PILL + theme.spacing.sm, x_of(index - 1) - PILL / 2)), y = 0 }
    end),
    children = { cell(computed({ shown, read }, function(now, index)
        return now.day[index] and forecast.clock(now.day[index].hour, now.full) or ""
    end), theme.FG, theme.font.xs, { bold = true, width = "fill", align = "center" }) },
}

-- The hours under the curve and its ends past the content read as part of it, so the pointer does too.
local graph = column {
    width = "fill",
    margin = { left = -OUT, right = -OUT },
    padding = { left = OUT, right = OUT },
    pointer = at,
    children = { chart, rect { width = "fill", children = { axis, pill } } },
}

local old = util.is(weather.status, "old")
local advice = row {
    width = "fill",
    spacing = theme.spacing.sm,
    children = {
        cell(shown:map(function(now) return now.advice end), theme.FG, theme.font.sm, { width = "fill" }),
        cell(computed({ weather.daily, week, ui.weather_day, old, store.clock_24h }, function(daily, all, offset, stale,
                                                                                              full)
            local day = all.days[offset + 1]
            return stale and "Couldn't update" or day and weather.daylight(daily, day.index, full) or ""
        end), util.choose(old, theme.PEACH, theme.DIM), theme.font.sm),
    },
}

-- ## The five values
-- Each keeps its place, so a pointer on the curve only changes the words.
local facts = computed({ shown, read }, function(now, index)
    return #now.day > 0 and forecast.facts(now.day, now.offset, index, now.full) or {}
end)
local SHARES = { 74, 80, 92, 74, 78 }
local values = row {
    width = "fill",
    margin = { top = theme.spacing.md },
    children = util.map({ 1, 2, 3, 4, 5 }, function(index)
        local fact = facts:map(function(all) return all[index] or { value = "", label = "" } end)
        local side = index == 1 and "start" or index == 5 and "end" or "center"
        return column { width = WIDTH * SHARES[index] / 398, children = {
            cell(fact:map(function(now) return now.value end),
                fact:map(function(now) return now.high and theme.PEACH or theme.FG end), theme.font.sm,
                { bold = true, width = "fill", align = side }),
            cell(fact:map(function(now) return now.label end), theme.DIM, theme.font.xs, { width = "fill", align = side }),
        } }
    end),
}

-- ## The ten days
-- Past the content on each side, so the first and last names end on the panel's edge.
local PAST = theme.spacing.sm
local REACH = WIDTH + PAST * 2
local TODAY = theme.weather_today_width
local function day_box(offset, count)
    local rest = (REACH - TODAY) / math.max(1, count - 1)
    return offset == 0 and { x = 0, width = TODAY } or { x = TODAY + (offset - 1) * rest, width = rest }
end

-- Between two grounds side by side. The whole box takes the click.
local BETWEEN = theme.spacing.xs
local function day_button(day, offset, count)
    local hovered = hover("weather-day-" .. offset)
    local chosen = util.is(ui.weather_day, offset)
    return rect {
        width = day_box(offset, count).width,
        height = theme.weather_day_height,
        hover = hovered,
        on_click = util.on_left(function() ui.weather_day:set(offset) end),
        children = {
            rect {
                width = "fill",
                height = "fill",
                margin = { left = BETWEEN / 2, right = BETWEEN / 2 },
                radius = theme.radius.md,
                background = computed({ hovered, chosen }, function(hot, on)
                    return hot and not on and theme.FILL or
                        theme.CLEAR
                end),
                animate = { background = theme.motion.hover },
            },
            column { width = "fill", padding = { top = theme.spacing.sm }, children = {
                cell(day.name, util.choose(chosen, theme.ACCENT, theme.FG), theme.font.sm, { align = "center" }),
                rect { width = "fill", height = theme.section_header_height + theme.spacing.md, children = {
                    glyph(day.flag and day.flag.glyph or weather.glyph(day.code), day.flag and day.flag.ink or ink(day.code),
                        theme.icon.lg, { align = "center", align_v = "center", font_variations = theme.symbol_axes.filled }),
                } },
                cell(degrees(day.high), theme.FG, theme.font.sm, { bold = true, align = "center" }),
                cell(degrees(day.low), theme.DIM, theme.font.sm, { align = "center" }),
            } },
        },
    }
end

local plate_box = computed({ ui.weather_day, week }, function(offset, all) return day_box(offset, #all.days) end)
-- A touchpad's parts of a notch add up to a day.
local turned = 0
local function turn(_, notches)
    turned = turned - notches
    local steps = turned > 0 and turned // 1 or -(-turned // 1)
    if steps == 0 then return end
    turned = turned - steps
    ui.weather_day:set(math.floor(math.max(0, math.min(#week:get().days - 1, ui.weather_day:get() + steps))))
end
local days = rect {
    margin = { top = OUT, left = -PAST, right = -PAST },
    width = REACH,
    height = theme.weather_day_height,
    on_wheel = turn,
    on_wheel_x = turn,
    children = {
        rect {
            width = plate_box:map(function(box) return box.width - BETWEEN end),
            height = "fill",
            radius = theme.radius.md,
            background = theme.ACCENT_LIGHT,
            translate = plate_box:map(function(box) return { x = box.x + BETWEEN / 2, y = 0 } end),
            animate = { translate = theme.motion.plate, width = theme.motion.plate },
        },
        row { children = week:map(function(all)
            local out = {}
            for index, day in ipairs(all.days) do out[index] = day_button(day, index - 1, #all.days) end
            return out
        end) },
    },
}

-- ## Without a reading
local function bone(width, height, props)
    local node = {
        width = width,
        height = height,
        radius = theme.radius.sm / 2,
        align_h = "center",
        background = theme.FILL_HOVER,
        animate = { opacity = { duration = 1800, keyframes = { 1, 0.4, 1 }, loops = "infinite" } },
    }
    for name, value in pairs(props or {}) do node[name] = value end
    return rect(node)
end
local function bones(count, height, sizes)
    local out = {}
    for index = 1, count do
        out[index] = column { width = "fill", height = height, spacing = theme.spacing.sm, align_v = "center",
            children = util.map(sizes, function(size) return bone(size[1], size[2], { radius = size[3] }) end) }
    end
    return row { width = "fill", homogeneous = true, children = out }
end
local DISC, LINE = theme.section_header_height, theme.spacing.md
local waiting = {
    row { width = "fill", height = DISC, align_v = "center", children = {
        bone(WIDTH / 2, LINE, { align_v = "center" }), rect { width = "fill" }, bone(WIDTH * 0.3, LINE, { align_v = "center" }),
    } },
    bone(WIDTH + OUT * 2, HEIGHT / 2,
        {
            radius = 0,
            margin = { top = theme.spacing.md + HEIGHT / 2, left = -OUT, right = -OUT },
            background = { gradient = "linear", stops = { { 0, theme.FILL_HOVER }, { 1, theme.CLEAR } } }
        }),
    bones(SLOTS, theme.control.lg, { { DISC, DISC, DISC / 2 }, { DISC, LINE } }),
    rect { width = "fill", height = theme.spacing.sm },
    bones(5, theme.control.lg, { { DISC * 2, LINE }, { DISC * 3, LINE } }),
    rect { width = "fill", height = OUT },
    bones(DAYS, theme.weather_day_height, { { DISC, DISC, DISC / 2 }, { DISC, LINE }, { DISC, LINE } }),
}

local broken = { rect { width = "fill", height = theme.clock_view_height - theme.control.md - theme.spacing.sm, children = {
    panel_empty_state("Couldn't reach the weather service", true, {
        icon = icons.weather_cloud,
        action = action_button("Try again", weather.refresh, "weather-retry", { glyph = icons.refresh, spinning = weather.fetching }),
    }),
} } }

local read_at = cell(computed({ weather.status, weather.fetching, weather.updated_at, mantle.clock },
    function(status, busy, when, clock)
        return busy and "Updating" or (status == "ok" or status == "old") and util.ago(when, clock.time) or ""
    end, ""), util.choose(old, theme.PEACH, theme.DIM), theme.font.sm)
local header = clock_header("weather", computed({ weather.status, shown, named }, function(status, now, risk)
    return status == "loading" and "Getting the weather" or status == "none" and "No weather yet"
        or title(now, risk)
end), { panel_action_icon(icons.refresh, weather.refresh, {
    slot = "weather-refresh",
    spinning = weather.fetching,
    visible = weather.status:map(function(status) return status ~= "none" end),
}) }, read_at)
local warned = computed({ weather.status, named }, function(status, risk)
    return (status == "ok" or status == "old") and risk and RISKS[risk.kind] or false
end)
table.insert(header.children, 1, glyph(warned:map(function(look) return look and look.glyph or "" end),
    warned:map(function(look) return look and look.ink or theme.DIM end), theme.icon.lg,
    {
        align_v = "center",
        visible = warned:map(function(look) return look ~= false end),
        font_variations = theme.symbol_axes.filled
    }))
-- The line under it belongs to it.
header.margin = { bottom = theme.spacing.xs }

local live = { advice, graph, values, days }
return {
    ink = ink,
    -- For the bar: `{ glyph, ink }` or false, and the line that says what it means, else the day's.
    warning = soon:map(function(risk) return risk and RISKS[risk.kind] end),
    summary = computed({ weather.status, today, soon }, function(status, now, risk)
        return (status == "ok" or status == "old") and title(now, risk or now.worst) or "No weather yet"
    end, "No weather yet"),
    view = column {
        width = "fill",
        children = {
            header,
            column {
                width = "fill",
                children = weather.status:map(function(status)
                    return status == "loading" and waiting or status == "none" and broken or live
                end),
            },
        },
    },
}

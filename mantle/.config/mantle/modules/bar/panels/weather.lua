-- The clock panel's weather: what the chosen day brings in words, its temperature as a curve with the rain
-- under it, and ten days to choose from.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local weather = require("lib.weather")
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

local function degrees(value) return string.format("%d°", math.floor((value or 0) + 0.5)) end
local function whole(value) return math.floor((value or 0) + 0.5) end

-- ## The day on show
local DAYS = 10
-- Once an hour, since the curve starts at the hour that runs.
local hour = util.minute:map(function(minute) return minute * 60 - os.date("*t", minute * 60).min * 60 end)

local week = computed({ weather.daily, util.today }, function(daily, noon)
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

local shown = computed({ weather.hourly, weather.daily, hour, ui.weather_day, week },
    function(hourly, daily, now, offset, all)
        local line = forecast.hours(hourly, daily, now, offset)
        local day = { table.unpack(line, forecast.OVERRUN + 1, #line - forecast.OVERRUN) }
        if #day == 0 then
            return {
                offset = offset,
                line = {},
                day = {},
                headline = "No forecast for this day",
                clothes =
                ""
            }
        end
        local next_wet
        for index = #all.days, 2, -1 do
            if all.days[index].code > 50 then next_wet = { offset = index - 1, code = all.days[index].code } end
        end
        return {
            offset = offset,
            line = line,
            day = day,
            low = all.low,
            high = all.high,
            headline = forecast.headline(day, now, offset, snows, next_wet),
            clothes = forecast.clothes(day, offset),
        }
    end)

-- ## The curve
local OUT = theme.spacing.lg
local WIDTH = theme.notification_panel_width - OUT * 2
local HEIGHT = theme.weather_curve_height
local FLOOR, RISE = HEIGHT * 66 / 84, HEIGHT / 2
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

local function slot(index, make)
    local place = (index - 1) * 3 + 2
    return make(shown:map(function(now) return now.day[place] or false end))
end
local function each_slot(make)
    local out = {}
    for index = 1, SLOTS do out[index] = slot(index, function(item) return make(item, index) end) end
    return out
end

local DOT = theme.spacing.sm
local function marker(index, visible, tail)
    local spot = computed({ index, shown }, function(place, now)
        local item = now.day[place]
        return item and { x = x_of(place - 1), y = y_of(now, item.temperature) } or { x = 0, y = 0 }
    end)
    return rect {
        width = DOT,
        height = tail and spot:map(function(point) return HEIGHT - point.y + DOT / 2 end) or DOT,
        visible = visible,
        translate = spot:map(function(point) return { x = point.x - DOT / 2, y = point.y - DOT / 2 } end),
        children = {
            rect { width = DOT, height = DOT, radius = DOT / 2, background = theme.FG },
            tail and rect { width = theme.border_width_medium, height = "fill", align_h = "center",
                background = { gradient = "linear", stops = { { 0, theme.FG }, { 1, theme.with_opacity(theme.FG, 0) } } } } or nil,
        },
    }
end

local chart = rect {
    width = "fill",
    height = HEIGHT,
    margin = { top = theme.spacing.sm },
    children = util.concat({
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
                            y = now and
                                y_of(day, now.temperature) - theme.control.xs - theme.border_width_medium or 0
                        }
                    end),
                    animate = { translate = theme.motion.resize },
                    children = { cell(item:map(function(now) return now and degrees(now.temperature) or "" end), theme.FG,
                        theme.font.sm, { bold = true, width = "fill", align = "center" }) },
                },
                cell(item:map(function(now)
                    return now and now.rain >= forecast.POSSIBLE and whole(now.rain) .. "%" or ""
                end), theme.FG, theme.font.xs, { bold = true, width = "fill", align = "center", align_v = "end" }),
            },
        }
    end), {
        -- Where today starts: now.
        marker(shown:map(function() return 1 end), computed({ shown, reading }, function(now, on)
            return now.offset == 0 and #now.day > 0 and not on
        end)),
        marker(read, reading, true),
    })),
}

local axis = row {
    width = "fill",
    padding = { top = theme.spacing.xs },
    homogeneous = true,
    children = each_slot(function(item)
        return column { width = "fill", children = {
            glyph(item:map(function(now) return now and weather.glyph(now.code, now.night) or "" end),
                item:map(function(now) return now and ink(now.code) or theme.DIM end), theme.icon.lg,
                { align = "center", font_variations = theme.symbol_axes.filled }),
            cell(item:map(function(now) return now and forecast.clock(now.hour) or "" end), theme.DIM, theme.font.xs,
                { align = "center" }),
        } }
    end),
}

-- The hours under the curve and its ends past the content read as part of it, so the pointer does too.
local graph = column {
    width = "fill",
    margin = { left = -OUT, right = -OUT },
    padding = { left = OUT, right = OUT },
    pointer = at,
    children = { chart, axis },
}

-- The advice, or the hour under the pointer.
local advice = row {
    width = "fill",
    spacing = theme.spacing.sm,
    children = {
        cell(computed({ shown, read }, function(now, index)
            local item = now.day[index]
            return item and string.format("%s: %s, feels like %s, %s %d%%, wind %d km/h", forecast.clock(item.hour),
                degrees(item.temperature), degrees(item.feels), snows(item.code) and "snow" or "rain", whole(item.rain),
                whole(item.wind)) or now.clothes
        end), theme.FG, theme.font.sm, { width = "fill" }),
        row {
            spacing = theme.spacing.xs,
            visible = util.choose(reading, false, true),
            children = {
                glyph(icons.weather_sunny, theme.DIM, theme.icon.sm, { align_v = "center" }),
                cell(computed({ weather.daily, week, ui.weather_day }, function(daily, all, offset)
                    local day = all.days[offset + 1]
                    return day and weather.daylight(daily, day.index) or ""
                end), theme.DIM, theme.font.sm),
            },
        },
    },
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

local function day_button(day, offset, count)
    local hovered = hover("weather-day-" .. offset)
    local chosen = util.is(ui.weather_day, offset)
    return column {
        width = day_box(offset, count).width,
        height = theme.weather_day_height,
        padding = { top = theme.spacing.sm },
        radius = theme.radius.md,
        hover = hovered,
        background = computed({ hovered, chosen }, function(hot, on) return hot and not on and theme.FILL or theme.CLEAR end),
        animate = { background = theme.motion.hover },
        on_click = util.on_left(function() ui.weather_day:set(offset) end),
        children = {
            cell(day.name, util.choose(chosen, theme.ACCENT, theme.FG), theme.font.sm, { align = "center" }),
            rect { width = "fill", height = theme.section_header_height + theme.spacing.md, children = {
                glyph(weather.glyph(day.code), ink(day.code), theme.icon.lg,
                    { align = "center", align_v = "center", font_variations = theme.symbol_axes.filled }),
            } },
            cell(degrees(day.high), theme.FG, theme.font.sm, { bold = true, align = "center" }),
            cell(degrees(day.low), theme.DIM, theme.font.sm, { align = "center" }),
        },
    }
end

local plate_box = computed({ ui.weather_day, week }, function(offset, all) return day_box(offset, #all.days) end)
local days = rect {
    margin = { top = OUT, left = -PAST, right = -PAST },
    width = REACH,
    height = theme.weather_day_height,
    children = {
        rect {
            width = plate_box:map(function(box) return box.width end),
            height = "fill",
            radius = theme.radius.md,
            background = theme.ACCENT_LIGHT,
            translate = plate_box:map(function(box) return { x = box.x, y = 0 } end),
            animate = { translate = theme.motion.plate, width = theme.motion.plate },
        },
        row { children = week:map(function(all)
            local out = {}
            for index, day in ipairs(all.days) do out[index] = day_button(day, index - 1, #all.days) end
            return out
        end) },
    },
}

local place = weather.location:map(function(where) return (where.place_name or ""):match("^[^,]*") end)
local foot = row {
    width = "fill",
    margin = { top = theme.spacing.lg },
    spacing = theme.spacing.sm,
    children = {
        cell(place, theme.FG, theme.font.sm,
            -- Leaves room for what went wrong.
            { max_width = WIDTH * 0.3, visible = place:map(function(name) return name ~= "" end) }),
        cell(computed({ weather.status, weather.fetching, weather.updated_at, mantle.clock }, function(status, busy, when,
                                                                                                       clock)
            return busy and "Updating" or
                status == "old" and "Couldn't update, read " .. util.ago(when, clock.time)
                or util.ago(when, clock.time)
        end, ""), util.choose(util.is(weather.status, "old"), theme.PEACH, theme.DIM), theme.font.sm, { width = "fill" }),
        cell(shown:map(function(now)
            if #now.day == 0 then return "" end
            if now.offset == 0 then return "Feels like " .. degrees(now.day[1].feels) end
            local wind = 0
            for _, item in ipairs(now.day) do wind = math.max(wind, item.wind) end
            return string.format("Wind %d km/h", whole(wind))
        end), theme.DIM, theme.font.sm),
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
    bones(SLOTS, theme.control.lg, { { DISC, DISC, DISC / 2 } }),
    rect { width = "fill", height = OUT },
    bones(DAYS, theme.weather_day_height, { { DISC, DISC, DISC / 2 }, { DISC, LINE }, { DISC, LINE } }),
}

local broken = { rect { width = "fill", height = theme.clock_view_height - theme.control.md - theme.spacing.sm, children = {
    panel_empty_state("Couldn't reach the weather service", true, {
        icon = icons.weather_cloud,
        action = action_button("Try again", weather.refresh, "weather-retry", { glyph = icons.refresh, spinning = weather.fetching }),
    }),
} } }

local header = clock_header("weather", computed({ weather.status, shown }, function(status, now)
    return status == "loading" and "Getting the weather" or status == "none" and "No weather yet" or now.headline
end), { panel_action_icon(icons.refresh, weather.refresh, {
    slot = "weather-refresh",
    spinning = weather.fetching,
    visible = weather.status:map(function(status) return status ~= "none" end),
}) })
-- The line under it belongs to it.
header.margin = { bottom = theme.spacing.xs }

local live = { advice, graph, days, foot }
return {
    ink = ink,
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

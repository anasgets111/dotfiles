-- What the clock panel's weather view says and draws for one day, read from open-meteo's `hourly` and
-- `daily` tables. No signals or nodes.
local util = require("lib.util")

local forecast = {}

-- From 50% it counts as rain; from 20% it is worth drawing.
local LIKELY = 50
forecast.POSSIBLE = 20
-- European air index, dust in µg/m³ and gusts in km/h. `HEAVY_DUST` is worth telling days ahead.
local BAD_AIR, DUST, HEAVY_DUST, STRONG_WIND = 100, 150, 300, 50
-- By how warm it feels, in degrees.
local COAT, JACKET = 5, 14
-- The line runs this many hours past both ends of the day, so it leaves by the panel's own edges.
forecast.OVERRUN = 2

---@class ForecastHour
---@field hour integer 0 to 23.
---@field temperature number
---@field feels number
---@field rain number Chance of rain or snow, 0 to 100.
---@field gusts number km/h
---@field uv number
---@field air number? European air index. Nil where its shorter forecast ends.
---@field dust number µg/m³
---@field code integer
---@field night boolean

local function midnight(now, offset)
    local day = os.date("*t", now)
    return os.time({ year = day.year, month = day.month, day = day.day + offset, hour = 0 })
end

---@param offset integer Days from today.
---@return string
function forecast.date(now, offset)
    return tostring(os.date("%Y-%m-%d", midnight(now, offset) + 43200))
end

-- The source leaves holes: the closest hour that has a value stands in.
local function nearest(values, index, count)
    for step = 0, count do
        local value = (values or {})[index - step] or (values or {})[index + step]
        if value then return value end
    end
end

-- One day of `hourly`: today's next 24 hours, any other day from midnight, with `OVERRUN` more on both sides.
-- By time string: the arrays start yesterday, and a forecast stored before midnight one day earlier still.
---@return ForecastHour[]
function forecast.hours(hourly, daily, air, now, offset)
    local start = offset == 0 and os.date("%Y-%m-%dT%H:00", now) or forecast.date(now, offset) .. "T00:00"
    local times = hourly.time or {}
    local first
    for index, time in ipairs(times) do
        if time == start then first = index end
    end
    if not first or (offset > 0 and not times[first + 23]) then return {} end
    local light = {}
    for index, date in ipairs(daily.time or {}) do
        light[date] = { (daily.sunrise or {})[index] or "", (daily.sunset or {})[index] or "~" }
    end
    local aired = {}
    for index, time in ipairs(air.time or {}) do aired[time] = index end
    local out = {}
    for step = -forecast.OVERRUN, 23 + forecast.OVERRUN do
        local index = math.max(1, math.min(#times, first + step))
        local time = times[index]
        local sun = light[time:sub(1, 10)] or { "", "~" }
        local function read(name, default) return (hourly[name] or {})[index] or default end
        local temperature = nearest(hourly.temperature_2m, index, #times)
        if not temperature then return {} end
        out[#out + 1] = {
            hour = tonumber(time:sub(12, 13)) or 0,
            temperature = temperature,
            feels = read("apparent_temperature", temperature),
            rain = read("precipitation_probability", 0),
            gusts = read("wind_gusts_10m", 0),
            uv = read("uv_index", 0),
            air = (air.european_aqi or {})[aired[time]],
            dust = (air.dust or {})[aired[time]] or 0,
            code = math.floor(read("weathercode", -1)),
            night = time < sun[1] or time > sun[2],
        }
    end
    return out
end

-- Times are "3 PM", or "15:00" with `full`, the store's `clock_24h`.
---@param hour integer
---@param full boolean
---@return string
function forecast.clock(hour, full)
    hour = hour % 24
    return full and string.format("%02d:00", hour)
        or string.format("%d %s", (hour - 1) % 12 + 1, hour < 12 and "AM" or "PM")
end

-- In a sentence.
local function word(hour, full)
    hour = hour % 24
    return not full and (hour == 12 and "noon" or hour == 0 and "midnight") or forecast.clock(hour, full)
end

local function span(from, to, full)
    if not full and from % 12 ~= 0 and to % 12 ~= 0 and (from % 24 < 12) == (to % 24 < 12) then
        return string.format("%d to %s", (from - 1) % 12 + 1, forecast.clock(to, full))
    end
    return word(from, full) .. " to " .. word(to, full)
end

local function awake(hour) return hour >= 7 and hour < 23 end

-- "Wed, ", as the day's button names it, or "" for today.
local function short_day(now, offset)
    return offset == 0 and "" or
        (offset > 6 and "Next " or "") .. os.date("%a", midnight(now, offset) + 43200) .. ", "
end

local function day_name(now, offset)
    if offset == 1 then return "Tomorrow" end
    return (offset > 6 and "Next " or "") .. os.date("%A", midnight(now, offset) + 43200)
end

---@param day ForecastHour[] The 24 hours on show.
---@param snows fun(code: integer): boolean
---@param next_wet { offset: integer, code: integer }|nil The next day after today with rain or snow.
---@return string
function forecast.headline(day, now, offset, snows, next_wet, full)
    -- Spells of rain as first and last hour; one dry hour does not end one.
    local spells, likeliest, snow = {}, day[1], false
    for index, hour in ipairs(day) do
        if hour.rain > likeliest.rain then likeliest = hour end
        if hour.rain >= LIKELY then
            snow = snow or snows(hour.code)
            local spell = spells[#spells]
            if spell and index - spell[2] <= 2 then spell[2] = index else spells[#spells + 1] = { index, index } end
        end
    end
    local what = snow and "snow" or "rain"
    -- Today's hours run on into tomorrow. A spell in the first or last hour on show has only its other end.
    local function tomorrow(hour) return offset == 0 and hour.hour < day[1].hour end
    local times = util.map(spells, function(spell)
        local from, to = day[spell[1]].hour, day[spell[2]].hour + 1
        if spell[1] == 1 then return "until " .. word(to, full) end
        local late = tomorrow(day[spell[1]])
        if spell[2] == #day then return (late and "tomorrow " or "") .. "from " .. word(from, full) end
        return (late and "tomorrow, " or "") .. span(from, to, full)
    end)
    local text
    if spells[1] and spells[1][2] - spells[1][1] >= 21 then
        text = what .. " all day"
    elseif #spells == 1 then
        text = what .. " " .. times[1]
    elseif #spells == 2 and offset == 0 and not tomorrow(day[spells[1][1]]) then
        -- The second one's hours would not fit; the curve says when.
        text = what .. " " .. times[1] .. " and " .. (tomorrow(day[spells[2][1]]) and "tomorrow" or "later")
    elseif #spells > 1 then
        -- With a day's name before it, more would not fit; the curve says when.
        text = what .. (tomorrow(day[spells[1][1]]) and " tomorrow, on and off" or " on and off")
    elseif likeliest.rain >= forecast.POSSIBLE then
        text = (snows(likeliest.code) and "snow" or "rain") .. " possible"
            .. (tomorrow(util.find(day, function(hour) return hour.rain >= forecast.POSSIBLE end)) and " tomorrow" or "")
    elseif offset > 0 then
        text = "no rain"
    elseif next_wet then
        text = (snows(next_wet.code) and "no snow until " or "no rain until ")
            .. (next_wet.offset == 1 and "tomorrow" or day_name(now, next_wet.offset):gsub("^N", "n"))
    else
        text = "no rain in sight"
    end
    return offset > 0 and short_day(now, offset) .. text or util.humanize(text)
end

---@class ForecastRisk
---@field kind "dust"|"wet"|"wind"|"air"|"fog"
---@field from integer First hour of the day on show, from 1.
---@field to integer Last one.

-- The worst comes first where an hour has two.
local function risk_of(hour)
    local bad = (hour.air or 0) >= BAD_AIR
    return bad and hour.dust > DUST and "dust"
        or hour.rain >= LIKELY and "wet"
        or hour.gusts >= STRONG_WIND and "wind"
        or bad and "air"
        or (hour.code == 45 or hour.code == 48) and "fog"
        or nil
end

---@param day ForecastHour[]
---@return ForecastRisk[]
function forecast.risks(day)
    local out = {}
    for index, hour in ipairs(day) do
        local kind, last = risk_of(hour), out[#out]
        if kind and last and last.kind == kind and last.to == index - 1 then
            last.to = index
        elseif kind then
            out[#out + 1] = { kind = kind, from = index, to = index }
        end
    end
    -- An hour of bad air or fog alone is noise.
    return util.filter(out, function(risk)
        return risk.to > risk.from or risk.kind == "wind" or risk.kind == "wet"
    end)
end

local WEIGHT = { dust = 4, wet = 3, wind = 3, air = 3, fog = 1 }
-- The one to name first: by its waking hours, so the night before never hides the day.
---@param risks ForecastRisk[]
---@return ForecastRisk|nil
function forecast.worst(risks, day)
    local worst, most = nil, 0
    for _, risk in ipairs(risks) do
        local hours = (risk.to - risk.from + 1) / 100
        for index = risk.from, risk.to do
            if awake(day[index].hour) then hours = hours + 1 end
        end
        if hours * WEIGHT[risk.kind] > most then worst, most = risk, hours * WEIGHT[risk.kind] end
    end
    return worst
end

---"Bad air 7 to 10 PM" or "Wed, dust 11 AM to 3 PM".
---@param name string
---@param risk ForecastRisk
---@return string
function forecast.warning(name, risk, day, now, offset, full)
    local from, to = day[risk.from].hour, day[risk.to].hour + 1
    local text = name:lower() .. " " .. (risk.from == 1 and risk.to == #day and "all day"
        or offset == 0 and risk.from == 1 and "until " .. word(to, full)
        or (offset == 0 and from < day[1].hour and "tomorrow, " or "")
        .. (risk.from == risk.to and "around " .. word(from, full) or span(from, to, full)))
    return offset > 0 and short_day(now, offset) .. text or util.humanize(text)
end

-- By date, what the daytime brings that the day's own icon does not say.
---@return table<string, "dust"|"wind">
function forecast.flags(hourly, air)
    local out = {}
    local function mark(source, name, least, kind)
        for index, time in ipairs(source.time or {}) do
            if awake(tonumber(time:sub(12, 13)) or 0) and ((source[name] or {})[index] or 0) >= least then
                out[time:sub(1, 10)] = kind
            end
        end
    end
    mark(hourly, "wind_gusts_10m", STRONG_WIND, "wind")
    mark(air, "dust", HEAVY_DUST, "dust")
    return out
end

-- ", heavy dust Wednesday", or "" without any in the week.
---@param flags table<string, string>
---@return string
function forecast.ahead(flags, now)
    for offset = 1, 6 do
        if flags[forecast.date(now, offset)] == "dust" then
            return ", heavy dust " .. os.date("%A", midnight(now, offset) + 43200)
        end
    end
    return ""
end

local AIR = { { 20, "Good" }, { 40, "Fair" }, { 60, "Moderate" }, { 80, "Poor" }, { 100, "Very poor" } }
local function air_word(index)
    if not index then return "No data" end
    local step = util.find(AIR, function(item) return index < item[1] end)
    return step and step[2] or "Extreme"
end

---The five values under the curve: of hour `index`, or with 0 the waking hours' worst and when.
---@param day ForecastHour[]
---@return { value: string, label: string, high?: boolean }[]
function forecast.facts(day, offset, index, full)
    local one = day[index]
    local hours = util.filter(day, function(hour) return awake(hour.hour) end)
    local function round(value) return math.floor(value + 0.5) end
    local function fact(name, label, least, say)
        local top = one or hours[1]
        for _, hour in ipairs(one and {} or hours) do
            if (hour[name] or -1) > (top[name] or -1) then top = hour end
        end
        local value = top[name]
        return {
            value = say(value),
            label = (one or round(value or 0) == 0) and label or label .. " at " .. forecast.clock(top.hour, full),
            high = value ~= nil and round(value) >= least,
        }
    end
    local now = one or offset == 0 and day[1]
    local low, high = math.huge, -math.huge
    for _, hour in ipairs(hours) do low, high = math.min(low, hour.feels), math.max(high, hour.feels) end
    return {
        {
            value = now and round(now.feels) .. "°" or string.format("%d° to %d°", round(low), round(high)),
            label = now and not one and "Feels like now" or "Feels like",
        },
        fact("air", "Air", BAD_AIR, air_word),
        fact("gusts", "Gusts", STRONG_WIND, function(value) return round(value) .. " km/h" end),
        fact("uv", "UV", 6, function(value) return tostring(round(value)) end),
        fact("rain", "Rain", LIKELY, function(value) return round(value) .. "%" end),
    }
end

---What to wear. A day ahead counts from 7 AM.
---@param day ForecastHour[]
---@return string
function forecast.clothes(day, offset, full)
    local hours = util.filter(day, function(hour) return offset == 0 or hour.hour > 6 end)
    local cold = util.filter(hours, function(hour) return hour.feels < JACKET end)
    local coat = util.find(cold, function(hour) return hour.feels < COAT end)
    local name = coat and "Coat" or "Jacket"
    if util.find(hours, function(hour) return hour.rain >= LIKELY end) then
        return "Take an umbrella" .. (#cold > 0 and " and a " .. name:lower() or "")
    elseif #cold == 0 then
        return "No jacket needed"
    elseif #cold == #hours then
        return name .. " all day"
    end
    local warm, chill
    for _, hour in ipairs(hours) do
        if hour.feels >= JACKET then
            warm = warm or hour
        elseif warm then
            chill = chill or hour
        end
    end
    if hours[1].feels >= JACKET then
        return name .. " after " .. word(chill.hour, full)
    end
    return name .. " until " .. word(warm.hour, full) .. (chill and " and after " .. word(chill.hour, full) or "")
end

return forecast

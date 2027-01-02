-- One hourly reading of open-meteo over `curl`, decoded in the exit callback, which is the only one
-- that knows the body is complete. Coordinates come from the timezone's city, not `ipapi.co` (429s
-- on its free tier); write `weather_location` to pin a place instead.
--
-- Retries and the refresh share one deadline, `next_attempt`, compared on `mantle.clock`'s 1 Hz
-- push, which survives a reload where a `timer` would not. `launcher/currency.lua` refreshes the same way.
--
-- Nothing is owed until `mantle.storage` has pushed, since the stored stamp says whether a launch
-- owes a request and its `0` default would spend one every time. A level test, not an edge: a reload
-- installs its handler after the capability has already pushed.
local icons = require("config.icons")
local store = require("lib.store")
local util = require("lib.util")

local weather = {}

local REFRESH_SECONDS = 3600
local RETRY_SECONDS = { 2, 4, 15, 60 }
-- A reload's kill exits nil. Counting that as a failure spends the short rungs, then the hour.
local KILLED_RETRY_SECONDS = 5
local MANUAL_FLOOR_SECONDS = 30

local GEOCODING_URL = "https://geocoding-api.open-meteo.com/v1/search?count=5&name="

-- WMO codes are sparse, so a lookup, and an unlisted one is "Unknown" rather than a `nil` to test.
local CODES = {
    [0] = { glyph = "weather_sunny", desc = "Clear" },
    [1] = { glyph = "weather_sunny", desc = "Mainly clear" },
    [2] = { glyph = "weather_cloud", desc = "Partly cloudy" },
    [3] = { glyph = "weather_cloud", desc = "Cloudy" },
    [45] = { glyph = "weather_fog", desc = "Fog" },
    [48] = { glyph = "weather_fog", desc = "Freezing fog" },
    [51] = { glyph = "weather_rain", desc = "Light drizzle" },
    [53] = { glyph = "weather_rain", desc = "Drizzle" },
    [55] = { glyph = "weather_rain", desc = "Heavy drizzle" },
    [56] = { glyph = "weather_snow", desc = "Light freezing drizzle" },
    [57] = { glyph = "weather_snow", desc = "Freezing drizzle" },
    [61] = { glyph = "weather_rain", desc = "Light rain" },
    [63] = { glyph = "weather_rain", desc = "Rain" },
    [65] = { glyph = "weather_rain", desc = "Heavy rain" },
    [66] = { glyph = "weather_snow", desc = "Light freezing rain" },
    [67] = { glyph = "weather_snow", desc = "Freezing rain" },
    [71] = { glyph = "weather_snow", desc = "Light snow" },
    [73] = { glyph = "weather_snow", desc = "Snow" },
    [75] = { glyph = "weather_snow", desc = "Heavy snow" },
    [77] = { glyph = "weather_snow", desc = "Snow grains" },
    [80] = { glyph = "weather_rain", desc = "Light showers" },
    [81] = { glyph = "weather_rain", desc = "Showers" },
    [82] = { glyph = "weather_rain", desc = "Violent showers" },
    [85] = { glyph = "weather_snow", desc = "Light snow showers" },
    [86] = { glyph = "weather_snow", desc = "Heavy snow showers" },
    [95] = { glyph = "weather_storm", desc = "Thunderstorm" },
    [96] = { glyph = "weather_storm", desc = "Thunderstorm, light hail" },
    [99] = { glyph = "weather_storm", desc = "Thunderstorm, heavy hail" },
}

---@param code integer|nil
---@return { glyph: string, desc: string }
function weather.info(code)
    return CODES[code or -1] or { glyph = "weather_cloud", desc = "Unknown" }
end

---@param night? boolean A clear sky draws the moon.
function weather.glyph(code, night)
    local name = weather.info(code).glyph
    return icons[night and name == "weather_sunny" and "weather_night" or name]
end

-- Off `lib/store.lua`, so a restart inside the hour draws before any request.
weather.code = store.weather_code
weather.temperature = store.weather_temperature
weather.daily = store.weather_daily
weather.hourly = store.weather_hourly
-- Hour by hour like `hourly`, but it ends some days earlier. An old one is only used for the hours it names.
weather.air = store.weather_air
weather.updated_at = store.weather_updated_at
weather.location = store.weather_location

local function epoch(iso)
    local year, month, day, hour, min = tostring(iso or ""):match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+)")
    return year and os.time({
        year = tonumber(year),
        month = tonumber(month),
        day = tonumber(day),
        hour = tonumber(hour),
        min = tonumber(min)
    })
end

-- By date, since a forecast stored before midnight still leads with the day before yesterday.
function weather.today_index(daily, now)
    local today = os.date("%Y-%m-%d", now)
    for index, date in ipairs(daily.time or {}) do
        if date == today then
            return index
        end
    end
end

-- Today's "10° to 20°", or "" without them.
weather.range = computed({ weather.daily, util.today }, function(daily, noon)
    local index = weather.today_index(daily, noon)
    local high, low = (daily.temperature_2m_max or {})[index], (daily.temperature_2m_min or {})[index]
    return high and low and string.format("%d° to %d°", math.floor(low + 0.5), math.floor(high + 0.5)) or ""
end, "")

-- Whether the sun is down now.
weather.night = computed({ weather.daily, util.minute }, function(daily, minute)
    local now = minute * 60
    local index = weather.today_index(daily, now)
    local rise, set = epoch((daily.sunrise or {})[index]), epoch((daily.sunset or {})[index])
    return rise ~= nil and set ~= nil and (now < rise or now >= set)
end, false)

---"6:50 AM to 5:04 PM", or "" without times, as in a polar winter.
function weather.daylight(daily, index, full)
    local rise, set = epoch((daily.sunrise or {})[index]), epoch((daily.sunset or {})[index])
    return rise and set and util.time(rise, full) .. " to " .. util.time(set, full) or ""
end

-- Not cached: a stale failure would read back as "Weather Unavailable" over a forecast on screen.
weather.failed = state("weather_failed", false)

-- What there is to show: "ok", "old" when the last fetch failed, "loading" or "none".
weather.status = computed({ weather.failed, weather.daily, weather.hourly, util.today },
    function(failed, daily, hourly, noon)
        if not (weather.today_index(daily, noon) and hourly.time) then
            return failed and "none" or "loading"
        end
        return failed and "old" or "ok"
    end)

-- `state`, not locals: a save keeps the backoff. A reload kills a live fetch, and its `exit_cb(nil)`
-- clears `in_flight` once the new top level has run. `0` means nothing is scheduled yet.
local in_flight = state("weather_fetching", false)
weather.fetching = in_flight
local retries = state("weather_retries", 0)
local next_attempt = state("weather_next_attempt", 0)

-- Retries only, and monotonic: setting the clock must not park one. A success clears it, so the
-- stored reading's own wall time, which also counts suspend, decides the next fetch.
local function schedule(seconds)
    next_attempt:set(mantle.clock:now() + seconds)
end

-- Ends a fetch without a reading. A `nil` code, as from a reload's kill, is not a failure: try again soon.
local function gave_up(code)
    in_flight:set(false)
    if code == nil then
        return schedule(KILLED_RETRY_SECONDS)
    end
    weather.failed:set(true)
    local attempt = retries:get() + 1
    local backoff = RETRY_SECONDS[attempt]
    -- Out of short retries: wait for the hour, and reset so that hour's cycle gets its own.
    retries:set(backoff and attempt or 0)
    schedule(backoff or REFRESH_SECONDS)
end

local function http_get(url, apply)
    util.fetch_json(url, function(data, code)
        if data == nil or not pcall(apply, data) then
            if code then log.warn(("weather: fetch failed (curl exited %s), retrying"):format(code)) end
            gave_up(code)
        end
    end)
end

-- After the forecast, which shows without it: a failure waits for the next hour.
local function fetch_air(latitude, longitude)
    util.fetch_json(string.format(
        "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=%s&longitude=%s"
        .. "&timezone=auto&forecast_days=7&past_days=1&hourly=european_aqi,dust",
        latitude, longitude), function(data, code)
        if data and type(data.hourly) == "table" then
            store:set("weather_air", data.hourly)
        elseif code == nil then
            return gave_up(nil)
        else
            log.warn(("weather: no air quality (curl exited %s)"):format(code))
        end
        in_flight:set(false)
    end)
end

local function fetch_weather(latitude, longitude)
    http_get(string.format(
        "https://api.open-meteo.com/v1/forecast?latitude=%s&longitude=%s&current_weather=true"
        .. "&timezone=auto&forecast_days=10&past_days=1"
        .. "&daily=temperature_2m_max,temperature_2m_min,weathercode,sunrise,sunset"
        .. "&hourly=temperature_2m,apparent_temperature,precipitation_probability,weathercode,wind_gusts_10m,uv_index",
        latitude, longitude), function(data)
        local current = data.current_weather
        assert(type(current) == "table" and type(data.hourly) == "table", "no current_weather or hourly")
        store:set("weather_code", math.floor(current.weathercode or -1))
        store:set("weather_temperature", math.floor((current.temperature or 0) + 0.5))
        store:set("weather_daily", data.daily)
        store:set("weather_hourly", data.hourly)
        store:set("weather_updated_at", os.time())
        weather.failed:set(false)
        retries:set(0)
        next_attempt:set(0)
        log.debug("weather:", current.temperature, "C, code", current.weathercode)
        fetch_air(latitude, longitude)
    end)
end

local function fetch_location(zone)
    local city = zone:match("([^/]+)$"):gsub("_", "%%20")
    http_get(GEOCODING_URL .. city, function(data)
        for _, place in ipairs(data.results or {}) do
            -- Load-bearing: unmatched, `Europe/Kiev` returns a Kiev in the Urals.
            if place.timezone == zone then
                store:set("weather_location", {
                    latitude = place.latitude,
                    longitude = place.longitude,
                    place_name = place.country and (place.name .. ", " .. place.country) or place.name,
                    timezone = zone,
                })
                fetch_weather(place.latitude, place.longitude)
                return
            end
        end
        error("no place in " .. zone)
    end)
end

-- Re-read each cycle so a machine that travels re-resolves; geocode only when the zone changed.
local function fetch()
    in_flight:set(true)
    process.capture("timedatectl", { "show", "-p", "Timezone", "--value" }, function(out, code)
        local zone = util.trim(out)
        if code ~= 0 or zone == "" then
            return gave_up(code)
        end
        local known = store.weather_location:get()
        if known and known.timezone == zone and known.latitude and known.longitude then
            fetch_weather(known.latitude, known.longitude)
        else
            fetch_location(zone)
        end
    end)
end

function weather.refresh()
    if in_flight:get() or os.time() - store.weather_updated_at:get() < MANUAL_FLOOR_SECONDS then
        return
    end
    retries:set(0)
    fetch()
end

-- Wall time gains on the monotonic clock only in suspend, or when the clock is set forward. Either
-- way a retry parked before it is stale.
local WAKE_GAP_SECONDS = 60
local clock_gap = nil

-- A parked retry waits out its delay; otherwise the stored reading's age decides.
local function due(system)
    local retry_at = next_attempt:get()
    if retry_at ~= 0 then
        return system.monotonic >= retry_at
    end
    -- A reading from the future means the clock was set back; fetch rather than wait it out.
    local age = system.time - store.weather_updated_at:get()
    return age < 0 or age >= REFRESH_SECONDS or store.weather_hourly:get().time == nil
end

mantle.clock:on_change(function(system)
    if not system then
        return
    end
    local gap = system.time - system.monotonic
    if clock_gap and gap - clock_gap > WAKE_GAP_SECONDS then
        retries:set(0)
        next_attempt:set(0)
    end
    clock_gap = gap
    if not in_flight:get() and mantle.storage:get() ~= nil and due(system) then
        fetch()
    end
end)

-- Offline or a login page outlasts the short retries, which then wait an hour.
mantle.network:on_change(function(network, before)
    local back = before and network.connected
        and (not before.connected or network.connectivity == "full" and before.connectivity ~= "full")
    if back and weather.failed:get() then
        retries:set(0)
        schedule(0)
    end
end)

---The weekday an ISO `YYYY-MM-DD` from `daily.time` names.
---@param iso string|nil
---@return string
function weather.weekday(iso)
    -- Noon, so a timezone shift cannot move the date across midnight and name the wrong weekday.
    local noon = epoch((iso or "") .. "T12:00")
    return noon and tostring(os.date("%a", noon)) or ""
end

return weather

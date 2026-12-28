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
    [0] = { glyph = "weather_sunny", desc = "Clear sky" },
    [1] = { glyph = "weather_sunny", desc = "Mainly clear" },
    [2] = { glyph = "weather_cloud", desc = "Partly cloudy" },
    [3] = { glyph = "weather_cloud", desc = "Overcast" },
    [45] = { glyph = "weather_fog", desc = "Fog" },
    [48] = { glyph = "weather_fog", desc = "Depositing rime fog" },
    [51] = { glyph = "weather_rain", desc = "Drizzle: Light" },
    [53] = { glyph = "weather_rain", desc = "Drizzle: Moderate" },
    [55] = { glyph = "weather_rain", desc = "Drizzle: Dense" },
    [56] = { glyph = "weather_snow", desc = "Freezing Drizzle: Light" },
    [57] = { glyph = "weather_snow", desc = "Freezing Drizzle: Dense" },
    [61] = { glyph = "weather_rain", desc = "Rain: Slight" },
    [63] = { glyph = "weather_rain", desc = "Rain: Moderate" },
    [65] = { glyph = "weather_rain", desc = "Rain: Heavy" },
    [66] = { glyph = "weather_snow", desc = "Freezing Rain: Light" },
    [67] = { glyph = "weather_snow", desc = "Freezing Rain: Heavy" },
    [71] = { glyph = "weather_snow", desc = "Snow fall: Slight" },
    [73] = { glyph = "weather_snow", desc = "Snow fall: Moderate" },
    [75] = { glyph = "weather_snow", desc = "Snow fall: Heavy" },
    [77] = { glyph = "weather_snow", desc = "Snow grains" },
    [80] = { glyph = "weather_rain", desc = "Rain showers: Slight" },
    [81] = { glyph = "weather_rain", desc = "Rain showers: Moderate" },
    [82] = { glyph = "weather_rain", desc = "Rain showers: Violent" },
    [85] = { glyph = "weather_snow", desc = "Snow showers: Slight" },
    [86] = { glyph = "weather_snow", desc = "Snow showers: Heavy" },
    [95] = { glyph = "weather_storm", desc = "Thunderstorm: Slight or moderate" },
    [96] = { glyph = "weather_storm", desc = "Thunderstorm with slight hail" },
    [99] = { glyph = "weather_storm", desc = "Thunderstorm with heavy hail" },
}

---@param code integer|nil
---@return { glyph: string, desc: string }
function weather.info(code)
    return CODES[code or -1] or { glyph = "weather_cloud", desc = "Unknown" }
end

function weather.glyph(code)
    return icons[weather.info(code).glyph]
end

-- Off `lib/store.lua`, so a restart inside the hour draws before any request.
weather.code = store.weather_code
weather.temperature = store.weather_temperature
weather.daily = store.weather_daily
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

---Where `now` falls in today's light: whether the sun is up, the share `travelled` of this day or night
---already gone, and the sunrise or sunset that ends it. `nil` without times, as in a polar winter.
---@return { day: boolean, travelled: number, turn: integer }|nil
local function sun(daily, now)
    local index = weather.today_index(daily, now)
    if not index then return nil end
    local rises, sets = daily.sunrise or {}, daily.sunset or {}
    local rise, set = epoch(rises[index]), epoch(sets[index])
    if not (rise and set) then return nil end
    local from, to = rise, set
    if now < rise then
        from, to = epoch(sets[index - 1]) or set - 86400, rise
    elseif now >= set then
        from, to = set, epoch(rises[index + 1]) or rise + 86400
    end
    return { day = from == rise, travelled = (now - from) / (to - from), turn = to }
end

-- The clock panel's sky: `shaders/sky.frag`'s condition index and the sun, once a minute.
local CONDITIONS = { weather_sunny = 0, weather_rain = 2, weather_storm = 2, weather_snow = 3 }
weather.sky = computed({ weather.code, weather.daily, util.minute }, function(code, daily, at)
    return {
        now = at * 60,
        condition = code < 0 and 4 or code == 2 and 5 or CONDITIONS[weather.info(code).glyph] or 1,
        sun = at > 0 and sun(daily, at * 60) or nil,
    }
end)

-- Not cached: a stale failure would read back as "Weather Unavailable" over a forecast on screen.
weather.failed = state("weather_failed", false)

-- `state`, not locals: a save keeps the backoff. A reload kills a live fetch, and its `exit_cb(nil)`
-- clears `in_flight` before the new evaluation runs. `0` means nothing is scheduled yet.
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

local function fetch_weather(latitude, longitude)
    http_get(string.format(
        "https://api.open-meteo.com/v1/forecast?latitude=%s&longitude=%s&current_weather=true"
        .. "&timezone=auto&forecast_days=10&past_days=1"
        .. "&daily=temperature_2m_max,temperature_2m_min,weathercode,sunrise,sunset",
        latitude, longitude), function(data)
        local current = data.current_weather
        assert(type(current) == "table", "no current_weather")
        store:set("weather_code", math.floor(current.weathercode or -1))
        store:set("weather_temperature", math.floor((current.temperature or 0) + 0.5))
        store:set("weather_daily", data.daily)
        store:set("weather_updated_at", os.time())
        in_flight:set(false)
        weather.failed:set(false)
        retries:set(0)
        next_attempt:set(0)
        log.debug("weather:", current.temperature, "C, code", current.weathercode)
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
    return age < 0 or age >= REFRESH_SECONDS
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

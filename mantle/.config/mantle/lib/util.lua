-- Shared helpers without UI nodes.
local icons = require("config.icons")
local theme = require("config.theme")
local util = {}

local function try(read, value)
    if value ~= nil then
        return pcall(read, value)
    end
end

-- Unhydrated reads show "--"; failed reads show "!".
function util.label(signal, read)
    return signal:map(function(value)
        local ok, text = try(read, value)
        return ok == false and "!" or (ok and text) or "--"
    end, "--")
end

--- `fn` mapped over a signal, or applied once to a plain value.
---@param value any
---@param fn fun(value: any): any
---@return any
function util.lift(value, fn)
    if type(value) == "userdata" then
        return value:map(fn)
    end
    return fn(value)
end

function util.choose(value, yes, no)
    return util.lift(value, function(on)
        if on then return yes end
        return no
    end)
end

-- Whether `signal` holds `value`.
function util.is(signal, value)
    return signal:map(function(current) return current == value end)
end

function util.find(items, predicate)
    for _, item in ipairs(items or {}) do
        if predicate(item) then
            return item
        end
    end
end

function util.filter(items, predicate)
    local kept = {}
    for _, item in ipairs(items or {}) do
        if predicate(item) then
            kept[#kept + 1] = item
        end
    end
    return kept
end

function util.chunk(items, size)
    local rows = {}
    for at = 1, #items, size do
        rows[#rows + 1] = { table.unpack(items, at, math.min(at + size - 1, #items)) }
    end
    return rows
end

--- Bold text runs for content that must carry its own weight.
---@param label string|Bound
---@return TextRun[]|Bound
function util.bold(label)
    return util.lift(label, function(shown)
        return { { text = shown, bold = true } }
    end)
end

---@param on Signal<boolean>
---@param label string
function util.bold_when(on, label)
    return on:map(function(enabled)
        return enabled and util.bold(label) or label
    end)
end

--- Copy both lists without the stack limit of `table.unpack`, reached by long install logs.
---@param first table|nil
---@param second table|nil
---@return table
function util.concat(first, second)
    first, second = first or {}, second or {}
    return table.move(second, 1, #second, #first + 1, table.move(first, 1, #first, 1, {}))
end

-- "low-power" as "Low power": dashes and underscores read as spaces, the first letter a capital.
function util.humanize(name)
    local words = tostring(name):gsub("[-_]", " ")
    return words:sub(1, 1):upper() .. words:sub(2)
end

--- Copy-on-write triggers a push without mutating a value under an unfinished resolve.
function util.with(source, key, value)
    local copy = {}
    for name, held in pairs(type(source) == "table" and source or {}) do
        copy[name] = held
    end
    copy[key] = value
    return copy
end

function util.battery_is_draining(state)
    return state == "discharging" or state == "empty"
end

-- Shared percentages for the indicator, notifications and automatic suspend.
util.battery_thresholds = { low = 20, critical = 10, suspend = 8 }

-- Red at critical, yellow at low, else `normal`.
---@param normal? Color
function util.battery_tint(level, normal)
    return level <= util.battery_thresholds.critical and theme.RED
        or level <= util.battery_thresholds.low and theme.YELLOW or normal
end

-- Only draining batteries cross these thresholds, so 14% on the charger cannot turn red.
function util.battery_at_most(battery, percent)
    return battery ~= nil and battery.present and util.battery_is_draining(battery.state)
        and battery.percent <= percent
end

-- `"2h 14m left"`, or `""`. UPower estimates one duration at a time, and neither while it learns
-- the rate, so an empty answer is ordinary in the first minute after a plug or a boot. A charge
-- `limit` above the percent scales UPower's time to 100% down to it.
function util.battery_eta(battery, limit)
    local seconds = battery.time_to_empty or battery.time_to_full
    if not seconds then
        return ""
    end
    local suffix = battery.time_to_empty and "left" or "to full"
    if not battery.time_to_empty and limit and battery.percent < limit then
        seconds = math.ceil(seconds * (limit - battery.percent) / (100 - battery.percent))
        suffix = "to " .. limit .. "%"
    end
    local hours, minutes = seconds // 3600, seconds % 3600 // 60
    return hours > 0 and string.format("%dh %02dm %s", hours, minutes, suffix)
        or string.format("%dm %s", minutes, suffix)
end

-- The percent each `icons.battery_charging` glyph draws.
local CHARGING_STEPS = { 20, 30, 50, 60, 80, 90, 100 }
function util.battery_glyph(battery)
    if battery == nil or not battery.present then
        return icons.battery_ac
    end
    -- A charge the limit holds gets the checked battery, a charging one its level with the bolt.
    if battery.state == "pending_charge" then
        return icons.battery_pending
    end
    if battery.state == "charging" or battery.state == "fully_charged" then
        for index, step in ipairs(CHARGING_STEPS) do
            if battery.percent <= step then return icons.battery_charging[index] end
        end
    end
    local bucket = math.floor(battery.percent / 20) + 1
    return icons.battery_levels[math.max(1, math.min(5, bucket))]
end

-- The first `count` characters; `sub` cuts bytes and would split a non-ASCII letter.
function util.first_letters(text, count)
    local stop = utf8.offset(text, count + 1)
    return text:sub(1, stop and stop - 1 or #text)
end

-- First letters of a name's first two words: "Ada Lovelace" is "AL". `upper` is byte-oriented, so a non-ASCII
-- initial keeps its case.
function util.initials(name)
    local letters, taken = "", 0
    for word in name:gmatch("%S+") do
        letters, taken = letters .. util.first_letters(word, 1):upper(), taken + 1
        if taken == 2 then break end
    end
    return letters ~= "" and letters or "U"
end

-- Desktop IDs, toplevel app IDs and tray IDs vary in case; the index keys are folded.
function util.app_entry(applications, app_id)
    local by_app_id = applications and applications.by_app_id
    if by_app_id == nil or app_id == nil or app_id == "" then
        return nil
    end
    local index = by_app_id[app_id] or by_app_id[string.lower(app_id)]
    return index and applications.entries[index]
end

---@param fallback? string The icon without an installed app. Default none.
function util.app_icon(entry, fallback)
    fallback = fallback or ""
    return mantle.applications:map(function(applications)
        local app = util.app_entry(applications, entry.app_id)
        return app and app.icon or fallback
    end, fallback)
end

-- Noon today: it changes once a day, so a reader re-resolves at midnight, not on each clock tick.
local function noon(time)
    local now = os.date("*t", time)
    return os.time({ year = now.year, month = now.month, day = now.day, hour = 12 })
end
util.today = mantle.clock:map(function(system) return noon(system.time) end, noon())
util.minute = mantle.clock:map(function(system) return system.time // 60 end, os.time() // 60)

function util.network_glyph(network)
    if network == nil then
        return icons.wifi_none
    end
    if network.ssid == "Ethernet" then
        return icons.ethernet
    end
    -- A dead radio and a live one joined to nothing are different pictures.
    if not network.networking_enabled or not network.wifi_enabled then
        return icons.wifi_off
    end
    if network.ssid == nil then
        return icons.wifi_none
    end
    return icons.wifi[util.signal_tier(util.primary_wifi(network).strength)]
end

local JOINING = { prepare = true, config = true, need_auth = true, ip_config = true, ip_check = true, secondaries = true }

-- The SSID a Wi-Fi device is joining, by the shell or by NetworkManager alone (autoconnect, roam,
-- nmcli): "" until association names it, else nil.
function util.wifi_joining(device)
    return device.connecting_ssid or JOINING[device.state] and (device.ssid or "") or nil
end

-- "Connecting to <ssid>…" for the first of `devices` joining, else nil.
function util.joining_text(devices)
    for _, device in ipairs(devices or {}) do
        local ssid = util.wifi_joining(device)
        if ssid then
            return ssid == "" and "Connecting…" or "Connecting to " .. ssid .. "…"
        end
    end
end

-- The primary Wi-Fi interface, or an empty table without Wi-Fi hardware.
function util.primary_wifi(network)
    return network and network.wifi_devices[1] or {}
end

function util.signal_tier(strength)
    local percent = strength or 0
    return percent >= 95 and 4 or percent >= 80 and 3 or percent >= 50 and 2 or 1
end

-- Stabilize the engine's HashMap order by name, then MAC. "\0" separates tied names.
function util.sorted_devices(devices)
    local out, keys = {}, {}
    for i, device in ipairs(devices or {}) do
        out[i] = device
        keys[device] = (device.name ~= "" and device.name:lower() or device.mac) .. "\0" .. device.mac
    end
    table.sort(out, function(left, right)
        return keys[left] < keys[right]
    end)
    return out
end

-- Band metadata lives in the AP list; wired links have no entry.
---@param network NetworkState?
---@return AccessPointInfo? # The associated access point, or `nil`.
function util.active_access_point(network)
    local wifi = util.primary_wifi(network)
    return util.find(wifi.available_networks or {}, function(ap) return ap.active end)
end

-- Shared tooltip ownership: leaving one button must not clear another button's hover.
function util.track_hover(key, name)
    return function(is_hovered)
        if is_hovered then
            key:set(name)
        elseif key:get() == name then
            key:set("")
        end
    end
end

-- A picker of four colours: `on` picks the first pair, off the second; each pair is hovered, then resting.
function util.tint(on, hovered)
    return function(on_hot, on_rest, hot, rest)
        return computed({ on, hovered }, function(is_on, is_hot)
            if is_on then
                return is_hot and on_hot or on_rest
            end
            return is_hot and hot or rest
        end)
    end
end

-- Hold the last value across nil or empty-string pushes; default to an empty string until one arrives.
function util.hold(signal, initial)
    local last = initial == nil and "" or initial
    return signal:map(function(value)
        last = value ~= nil and value ~= "" and value or last
        return last
    end)
end

function util.shown_when(signal, predicate)
    return signal:map(function(value) return util.read_bool(value, predicate) end)
end

-- Fit whole rows so the scrolling edge never cuts through one. A list that scrolls never ends its view
-- on an item `trails` rejects, such as a section header with its rows out of sight.
---@param trails? fun(item: any): boolean
function util.fit_height(items, budget, spacing, height_of, trails)
    local total, before = 0, 0
    for index, item in ipairs(items) do
        local grown = total + (index > 1 and spacing or 0) + height_of(item)
        if grown > budget then
            return index > 2 and trails and not trails(items[index - 1]) and before or total
        end
        before, total = total, grown
    end
    return total
end

-- Keep the surface mapped through its exit tween.
function util.linger(signal, ms)
    return computed({ signal, delay(signal, ms) }, function(now, was)
        -- Before its first change, delay can hold 0. Lua treats 0 as truthy, so compare with true.
        return now == true or was == true
    end)
end

-- Missing, failed or non-true reads leave the toggle off.
function util.read_bool(value, read)
    local ok, result = try(read, value)
    return ok == true and result == true
end

-- "4:05", or "1:04:05" from an hour up.
function util.clock(seconds)
    seconds = math.max(0, math.floor(seconds))
    if seconds >= 3600 then
        return string.format("%d:%02d:%02d", seconds // 3600, seconds // 60 % 60, seconds % 60)
    end
    return string.format("%d:%02d", seconds // 60, seconds % 60)
end

-- Whitespace off both ends, in one pass: `%s+$` would retry from every space of a long run.
function util.trim(text)
    text = tostring(text or "")
    local from = text:find("%S")
    return from and text:match(".*%S", from) or ""
end

-- Drops only commas that group thousands: `1,50` is a decimal elsewhere, so its comma stays.
function util.ungroup(text)
    return (text:gsub("%f[%d.][1-9]%d?%d?,[%d,.]+", function(number)
        return (number:gsub(",(%d%d%d)%f[%D]", "%1"))
    end))
end

function util.thousands(formatted)
    local sign, digits, rest = formatted:match("^(%-?)(%d+)(.*)$")
    if not digits then
        return formatted
    end
    local grouped = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return sign .. grouped .. rest
end

-- 1024-based units, matching pacman's package sizes.
local BYTE_UNITS = { "B", "KiB", "MiB", "GiB" }
function util.bytes(count)
    local size, unit = count, 1
    while size >= 1024 and unit < #BYTE_UNITS do
        size, unit = size / 1024, unit + 1
    end
    return string.format(unit == 1 and "%d %s" or "%.1f %s", size, BYTE_UNITS[unit])
end

-- "2 d 3 h", "3 h 48 m", or "18 m" inside the hour.
function util.duration(seconds)
    local minutes = math.floor(math.max(0, seconds) / 60)
    local days, hours = minutes // 1440, minutes // 60 % 24
    return days > 0 and string.format("%d d %d h", days, hours) or
        hours > 0 and string.format("%d h %d m", hours, minutes % 60) or string.format("%d m", minutes)
end

-- How long since `at`: "5 min", "3 h" or "2 d", and "" inside the first minute.
function util.age(at, now)
    local seconds = now - at
    if seconds < 60 then
        return ""
    elseif seconds < 3600 then
        return string.format("%d min", seconds // 60)
    elseif seconds < 86400 then
        return string.format("%d h", seconds // 3600)
    end
    return string.format("%d d", seconds // 86400)
end

function util.ago(at, now)
    local age = util.age(at, now)
    return age == "" and "just now" or age .. " ago"
end

-- A 0..1 share as a clamped percentage `width` or `height`.
function util.percent(fraction)
    return string.format("%.2f%%", math.max(0, math.min(1, fraction)) * 100)
end

-- The time when `at` is on `now`'s day, otherwise the date and time. Fixed twelve-hour clock.
function util.stamp(at, now)
    local same_day = os.date("%Y%j", at) == os.date("%Y%j", now)
    return os.date(same_day and "%I:%M %p" or "%b %d, %I:%M %p", at)
end

-- No log, no retry. Decode the complete body only after a successful exit.
function util.fetch_json(url, on_done)
    process.capture("curl", { "-fsS", "--max-time", "5", url }, function(body, code)
        local decoded = code == 0 and json.decode(body) or nil
        on_done(type(decoded) == "table" and decoded or nil, code)
    end)
end

-- A table seed survives reloads. Nested auth prompts restore the saved layout on the last close.
local layout_restore = state("layout_restore", { saved = -1, count = 0 })

function util.auto_english_layout(capability)
    capability:on_change(function(current, previous)
        local now = current ~= nil and current.active
        local was = previous ~= nil and previous.active
        local held = layout_restore:get()
        local saved, count = held.saved, held.count
        if now and not was then
            if count == 0 then
                local keyboard = mantle.keyboard:get()
                local index = keyboard and keyboard.active_layout_index or 0
                saved = index > 0 and index or -1
                if index > 0 then
                    mantle.keyboard:switch_layout(0)
                end
            end
            count = count + 1
        elseif was and not now then
            count = math.max(0, count - 1)
            if count == 0 and saved >= 0 then
                mantle.keyboard:switch_layout(saved)
                saved = -1
            end
        else
            return
        end
        layout_restore:set({ saved = saved, count = count })
    end)
end

return util

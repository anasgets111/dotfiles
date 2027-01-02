-- Shared helpers without UI nodes.
local util = {}

-- Unhydrated reads show "--"; failed reads show "!".
function util.label(signal, read)
    return signal:map(function(value)
        if value == nil then return "--" end
        local ok, text = pcall(read, value)
        return not ok and "!" or text or "--"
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

--- `computed` where any of `values` may be plain: `fn` of them, a signal only when one of them is.
function util.computed_or(values, fn)
    local deps, at = {}, {}
    for index, value in ipairs(values) do
        if type(value) == "userdata" then deps[#deps + 1], at[#at + 1] = value, index end
    end
    if #deps == 0 then return fn(table.unpack(values)) end
    return computed(deps, function(...)
        local now = { table.unpack(values) }
        for index, value in ipairs({ ... }) do now[at[index]] = value end
        return fn(table.unpack(now))
    end)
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

-- Called first by every control's click. `modules/global/modal_host.lua` gives the typing back to its field here, since
-- the engine takes it on any press and gives it only to a click; what the click itself asks for comes after and wins.
util.clicked = function() end

-- A click handler that runs `fn` on the left button only.
function util.on_left(fn)
    return function(_, button)
        util.clicked()
        if button == "left" then fn() end
    end
end

--- The one after `now`, round to the first.
function util.following(items, now)
    for index, item in ipairs(items) do
        if item == now then return items[index % #items + 1] end
    end
    return items[1]
end

-- `fn` of each item, in order; `fn` must not return nil.
function util.map(items, fn)
    local out = {}
    for index, item in ipairs(items or {}) do
        out[index] = fn(item)
    end
    return out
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

-- A namer for list keys that may repeat: in call order "a", "a#2", "a#3", so a single one keeps its own name.
function util.unique_keys()
    local seen = {}
    return function(key)
        seen[key] = (seen[key] or 0) + 1
        return seen[key] == 1 and key or key .. "#" .. seen[key]
    end
end

-- Appends `rows`, if any, to a list's `out` under a header row; `follows` marks a header below other rows. No desktop
-- id has the key's colon.
function util.add_section(out, label, rows)
    if #rows > 0 then
        out[#out + 1] = { kind = "header", label = label, key = "header:" .. label, follows = #out > 0 }
        table.move(rows, 1, #rows, #out + 1, out)
    end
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

-- A name that stands beside its icon in any script: the mark starts the line at the left, where a right-to-left one
-- would go to the far end, and the isolate keeps the name's own order. `mirrored` starts it at the right.
---@param label string|TextRun[]|Bound Runs stay as they are.
---@param mirrored? boolean
function util.name(label, mirrored)
    return util.lift(label, function(shown)
        return type(shown) == "string" and (mirrored or shown:find("[\x80-\xFF]"))
            and (mirrored and "\u{200F}" or "\u{200E}") .. "\u{2068}" .. shown .. "\u{2069}" or shown
    end)
end

-- Whether the first letter of `text` is of a right-to-left script; `nil` without a letter.
---@param text string
---@return boolean?
function util.right_to_left(text)
    for _, code in utf8.codes(text, true) do
        if code >= 0x590 and code <= 0x8FF or code >= 0xFB1D and code <= 0xFDFF or code >= 0xFE70 and code <= 0xFEFC then
            return true
        elseif code < 0x80 and string.char(code):find("%a") or code >= 0xC0 and code < 0x2000
            or code >= 0x3040 and code < 0xD800 then
            return false
        end
    end
end

--- Copy both lists without the stack limit of `table.unpack`, reached by long install logs.
---@param first table|nil
---@param second table|nil
---@return table
function util.concat(first, second)
    first, second = first or {}, second or {}
    return table.move(second, 1, #second, #first + 1, table.move(first, 1, #first, 1, {}))
end

-- "wrong password" as "Wrong password.": a service's own words as a sentence.
function util.sentence(message)
    local words = util.trim(message)
    return words:sub(1, 1):upper() .. words:sub(2) .. (words:find("[%.!%?]$") and "" or ".")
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

-- The name of the screen being worked on, or "": only its output carries `focused_workspace`.
function util.focused_output(workspaces)
    local output = util.find(workspaces and workspaces.outputs, function(item) return item.focused_workspace ~= nil end)
    return output and output.name or ""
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

-- A copy in name order, since the engine's HashMap order shuffles. Ties go by `field`, the default `id` or a
-- Bluetooth device's `mac`, which "\0" separates from the name. One without a name sorts by it, as its panel shows it.
function util.sorted_by_name(items, field)
    local out, keys = {}, {}
    for i, item in ipairs(items or {}) do
        out[i] = item
        local own = item[field or "id"]
        keys[item] = (item.name ~= "" and item.name:lower() or own) .. "\0" .. own
    end
    table.sort(out, function(left, right)
        return keys[left] < keys[right]
    end)
    return out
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

-- The height of a scrolling list: all of it within `budget`, else whole rows plus `peek` of the next one.
---@param peek? number Default 0.
function util.fit_height(items, budget, spacing, height_of, peek)
    local next_row = peek and spacing + peek or 0
    local total, fit = 0, budget
    for index, item in ipairs(items) do
        total = total + (index > 1 and spacing or 0) + height_of(item)
        if total + next_row <= budget then fit = total + next_row end
    end
    return total <= budget and total or fit
end

-- Keep the surface mapped through its exit tween.
function util.linger(signal, ms)
    return computed({ signal, delay(signal, ms) }, function(now, was)
        -- Before its first change, delay can hold 0. Lua treats 0 as truthy, so compare with true.
        return now == true or was == true
    end)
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

-- "1:33 PM", or "13:33" with `full`, the store's `clock_24h`.
function util.time(at, full)
    return full and tostring(os.date("%H:%M", at)) or (os.date("%I:%M %p", at):gsub("^0", ""))
end

-- A command's non-empty output lines, whatever its exit; no call when a signal ended it or it could not start.
function util.lines(command, args, on_done)
    process.capture(command, args, function(body, code)
        if code == nil then
            return
        end
        local found = {}
        for line in body:gmatch("[^\n]+") do
            found[#found + 1] = line
        end
        on_done(found)
    end)
end

-- No log, no retry. Decode the complete body only after a successful exit.
function util.fetch_json(url, on_done)
    process.capture("curl", { "-fsS", "--max-time", "5", url }, function(body, code)
        local decoded = code == 0 and json.decode(body) or nil
        on_done(type(decoded) == "table" and decoded or nil, code)
    end)
end

return util

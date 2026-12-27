-- Notification feed helpers with no nodes or signals: body runs and links, popup identity, grouping
-- and history sections.
local util = require("lib.util")

local notifications = {}

-- Bare web and file addresses in unlinked text become links; `<a href>` targets are kept. Trailing
-- sentence punctuation is stripped.
local URL_PATTERNS = { "%f[%S]https?://[^%s<>'\"]+", "%f[%S]file://[^%s<>'\"]+" }

-- Text runs and inline picture paths, in one pass.
-- Split bare URLs directly into runs; already-linked spans keep the sender's target.
function notifications.notification_body(spans, link_color)
    local runs, images = {}, {}
    local function append(span, text, href)
        local is_link = href ~= nil and href ~= ""
        if text and text ~= "" then
            runs[#runs + 1] = {
                text = text,
                bold = span.bold or false,
                italic = span.italic or false,
                underline = span.underline or is_link,
                color = is_link and link_color or nil,
                href = is_link and href or nil,
            }
        end
    end
    for _, span in ipairs(spans or {}) do
        local text = span.kind == "text" and (span.href == nil or span.href == "") and span.text or nil
        if not text then
            if span.kind == "text" then
                append(span, span.text, span.href)
            elseif span.kind == "image" and span.image_path then
                images[#images + 1] = span.image_path
            end
        else
            local at = 1
            while at <= #text do
                local first, last
                for _, pattern in ipairs(URL_PATTERNS) do
                    local from, to = text:find(pattern, at)
                    if from and (not first or from < first) then
                        first, last = from, to
                    end
                end
                if not first then
                    break
                end
                local href = text:sub(first, last):gsub("[.,;:!?]+$", "")
                last = first + #href - 1
                if first > at then
                    append(span, text:sub(at, first - 1), span.href)
                end
                append(span, href, href)
                at = last + 1
            end
            append(span, text:sub(at), span.href)
        end
    end
    return runs, images
end

-- Content identity for popup bookkeeping. Include `timestamp`, not only id: `replaces_id` reuses an
-- id for new content, while timestamp changes on every `Notify` and otherwise stays put.
function notifications.notification_key(notification)
    return string.format("%d:%d", notification.id or 0, notification.timestamp or 0)
end

-- What the history panel lists, which the bell counts and Clear all removes. `transient` asks to be
-- popup-only, and low urgency is chatter ("now playing", "download started") nobody returns to.
function notifications.history(payload)
    return util.filter((payload and payload.feed) or {}, function(notification)
        return not notification.transient and notification.urgency ~= "low"
    end)
end

-- One by one, since the capability has no batch dismiss.
function notifications.dismiss(list)
    for _, notification in ipairs(list) do
        mantle.notifications:dismiss(notification.id)
    end
end

-- Whether history should still hold it at `now`: critical until acted on, the rest for a day.
local HISTORY_SECONDS = 86400
function notifications.stale(notification, now)
    return notification.urgency ~= "critical" and (notification.timestamp or 0) < now - HISTORY_SECONDS
end

-- A held popup's age: nothing under a minute, then minutes, hours or days.
function notifications.age(now, timestamp)
    local seconds = now - (timestamp or now)
    if seconds < 60 then
        return ""
    elseif seconds < 3600 then
        return string.format("%d min", seconds // 60)
    elseif seconds < 86400 then
        return string.format("%d h", seconds // 3600)
    end
    return string.format("%d d", seconds // 86400)
end

-- The card a notification joins: `desktop_entry` (stable, and looks up the installed name and icon),
-- else `app_name`. Critical ones keep their own card, so later chatter cannot bury an alarm.
function notifications.group_key(notification)
    local entry_id = notification.desktop_entry
    return (entry_id and string.lower(entry_id) or (notification.app_name or "?"))
        .. (notification.urgency == "critical" and ":urgent" or "")
end

-- One card per sending app. Critical first, then newest; the key breaks equal-second ties.
function notifications.group_notifications(feed, applications)
    local groups, by_key = {}, {}
    for _, notification in ipairs(feed or {}) do
        local entry_id = notification.desktop_entry
        local key = notifications.group_key(notification)
        local group = by_key[key]
        if group == nil then
            local entry = util.app_entry(applications, entry_id)
            group = {
                key = key,
                app_name = (entry and entry.name) or notification.app_name or "?",
                app_icon = (entry and entry.icon) or notification.app_icon,
                urgency = notification.urgency or "normal",
                latest = notification.timestamp or 0,
                items = {},
            }
            by_key[key] = group
            groups[#groups + 1] = group
        end
        group.items[#group.items + 1] = notification
        -- An update renews an entry's time without moving it, so the first is not always the newest.
        group.latest = math.max(group.latest, notification.timestamp or 0)
    end
    table.sort(groups, function(left, right)
        local left_critical, right_critical = left.urgency == "critical", right.urgency == "critical"
        if left_critical ~= right_critical then
            return left_critical
        end
        if left.latest ~= right.latest then
            return left.latest > right.latest
        end
        return left.key < right.key
    end)
    return groups
end

-- Notification id to its place in groups as shown and the time that filed it, for `group_held`.
function notifications.places(groups)
    local places, count = {}, 0
    for _, group in ipairs(groups) do
        for _, notification in ipairs(group.items or {}) do
            count = count + 1
            places[tostring(notification.id)] = { at = count, latest = group.latest }
        end
    end
    return places
end

-- `group_notifications`, but in the held places while there are any, so an update that renews a
-- timestamp moves nothing. Returns the groups, then what arrived since, newest first.
function notifications.group_held(feed, applications, places)
    if next(places) == nil then
        return notifications.group_notifications(feed, applications), {}
    end
    local kept, fresh = {}, {}
    for _, notification in ipairs(feed) do
        table.insert(places[tostring(notification.id)] and kept or fresh, notification)
    end
    -- Everything held is gone, so there is nothing left to hold still.
    if #kept == 0 then
        return notifications.group_notifications(feed, applications), {}
    end
    local function before(left, right) return places[tostring(left.id)].at < places[tostring(right.id)].at end
    table.sort(kept, before)
    local groups = notifications.group_notifications(kept, applications)
    table.sort(groups, function(left, right) return before(left.items[1], right.items[1]) end)
    for _, group in ipairs(groups) do
        group.latest = places[tostring(group.items[1].id)].latest
    end
    return groups, fresh
end

-- History sections flattened for `list`, with `kind = "header"` rows. Colon keys cannot collide with
-- desktop ids.
function notifications.notification_sections(groups, now)
    local today = os.date("*t", now)
    local today_start = os.time({ year = today.year, month = today.month, day = today.day, hour = 0 })
    local buckets = {
        { label = "urgent",    items = {} },
        { label = "today",     items = {} },
        { label = "yesterday", items = {} },
        { label = "earlier",   items = {} },
    }
    for _, group in ipairs(groups or {}) do
        local index = group.urgency == "critical" and 1 or group.latest >= today_start and 2
            or group.latest >= today_start - 86400 and 3 or 4
        table.insert(buckets[index].items, group)
    end
    local sections = {}
    for _, bucket in ipairs(buckets) do
        if #bucket.items > 0 then
            sections[#sections + 1] = { kind = "header", key = "header:" .. bucket.label, label = bucket.label }
            for _, group in ipairs(bucket.items) do
                sections[#sections + 1] = group
            end
        end
    end
    return sections
end

-- History arrival: "02:32 PM" today, else "Wed 02:32 PM". Sections name the day, but a group listed
-- under today can hold older messages.
function notifications.absolute_time(timestamp)
    local today = os.date("%x", timestamp or 0) == os.date("%x")
    return os.date(today and "%I:%M %p" or "%a %I:%M %p", timestamp or 0)
end

return notifications

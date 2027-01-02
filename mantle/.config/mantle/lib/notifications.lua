-- Notification feed helpers with no nodes or signals: body runs and links, popup identity and
-- grouping.
local util = require("lib.util")

local notifications = {}

-- Bare web addresses in unlinked text become links, without trailing sentence punctuation.
local URL_PATTERN = "%f[%S]https?://[^%s<>'\"]+"
-- What `open_url` accepts; an `<a href>` to anything else stays plain text.
local OPENABLE = { http = true, https = true, mailto = true }

-- Text runs and inline picture paths, in one pass.
-- Split bare URLs directly into runs; already-linked spans keep the sender's target.
function notifications.notification_body(spans, link_color)
    local runs, images = {}, {}
    local function append(span, text, href)
        local is_link = OPENABLE[(href or ""):lower():match("^(%a+):")] or false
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
                local first, last = text:find(URL_PATTERN, at)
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

-- These say what holds only while the shell runs, and it sends them again.
local OWN = { Battery = true, ["System Updates"] = true }
-- As many as the next start gets back.
local KEPT = 50

-- What a start can show again of `list`, newest first: display fields only, since the restart disconnects the sender
-- and deletes its picture. `was` is the `notification_key` it had.
function notifications.records(list)
    local out = {}
    for _, notification in ipairs(list) do
        if #out == KEPT then break end
        if not OWN[notification.app_name] then
            out[#out + 1] = {
                was = notification.id < 0 and notification.was or notifications.notification_key(notification),
                timestamp = notification.timestamp,
                app_name = notification.app_name,
                desktop_entry = notification.desktop_entry,
                app_icon = notification.app_icon,
                summary = notification.summary,
                body = util.filter(notification.body, function(span) return span.kind == "text" end),
                urgency = notification.urgency,
            }
        end
    end
    return out
end

-- `records` as notifications, less what is too old or still in `feed`. The server counts ids from 1 again at each
-- start, so theirs are below 0; the server never gets one.
function notifications.restored(records, feed, now)
    local live, out = {}, {}
    for _, notification in ipairs(feed) do live[notifications.notification_key(notification)] = true end
    for index, record in ipairs(records) do
        if not live[record.was] and not notifications.stale(record, now) then
            local copy = util.with(util.with(record, "id", -index), "actions", {})
            copy.has_reply, copy.has_default_action, copy.expired, copy.transient = false, false, true, false
            out[#out + 1] = copy
        end
    end
    return out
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

-- `list` as what `places` holds, in that order, and what arrived since, in the list's own.
function notifications.split_held(list, places)
    local kept, fresh = {}, {}
    for _, notification in ipairs(list) do
        table.insert(places[tostring(notification.id)] and kept or fresh, notification)
    end
    table.sort(kept, function(left, right)
        return places[tostring(left.id)].at < places[tostring(right.id)].at
    end)
    return kept, fresh
end

-- `group_notifications`, but in the held places while there are any, so an update that renews a
-- timestamp moves nothing. Returns the groups, then what arrived since, newest first.
function notifications.group_held(feed, applications, places)
    local kept, fresh = notifications.split_held(feed, places)
    -- Nothing is held, or everything held is gone.
    if #kept == 0 then
        return notifications.group_notifications(feed, applications), {}
    end
    local groups = notifications.group_notifications(kept, applications)
    local function place(group) return places[tostring(group.items[1].id)] end
    table.sort(groups, function(left, right) return place(left).at < place(right).at end)
    for _, group in ipairs(groups) do
        group.latest = place(group).latest
    end
    return groups, fresh
end

-- History arrival: "2:32 PM" today, else "Wed 2:32 PM"; `full` as in `util.time`.
function notifications.absolute_time(timestamp, full)
    local at = timestamp or 0
    local today = os.date("%x", at) == os.date("%x")
    return (today and "" or os.date("%a ", at)) .. util.time(at, full)
end

return notifications

-- The one player the media panel, the bar and the media keys act on. A pick is kept by id, so the list
-- changing never shifts it. A player that starts playing takes over unless the chosen one is playing
-- too, and one already playing does when the chosen one quits.
local util = require("lib.util")

local media = {}

local chosen = state("media_player_id", "")

local function pick(players, id)
    return util.find(players, function(player) return player.id == id end)
        or util.find(players, function(player) return player.play_state == "playing" end)
        or players[1]
        or false
end

media.selected = computed({ mantle.mpris, chosen }, function(mpris, id)
    return pick(mpris.players, id)
end, false)

-- Chooses the next player in `players` order, wrapping.
function media.next_player()
    local mpris = mantle.mpris:get()
    local players = (mpris and mpris.players) or {}
    local current = media.selected:get()
    for index, player in ipairs(players) do
        if current and player.id == current.id then
            chosen:set(players[index % #players + 1].id)
            return
        end
    end
end

local was_playing = {}
mantle.mpris:on_change(function(mpris)
    local players = (mpris and mpris.players) or {}
    local id = chosen:get()
    local current = util.find(players, function(player) return player.id == id end)
    local now = {}
    for _, player in ipairs(players) do
        now[player.id] = player.play_state == "playing"
        if now[player.id] and (not current or not was_playing[player.id] and current.play_state ~= "playing") then
            current = player
            chosen:set(player.id)
        end
    end
    was_playing = now
end)

-- The last seek: its player, target and the clock second it was made.
local seek = state("media_seek_target", { id = "", position = 0, at = 0 })

-- Microseconds played, or `-1` when the player never answered. `position` is valid only at
-- `position_updated_at` and nothing polls it, so this extrapolates from that stamp, which shares
-- `CLOCK_MONOTONIC` with `mantle.clock`. The engine keeps the stamp while a player repeats a reading
-- and restamps on play and pause, so the pair is all a clock needs.
--
-- A quiet player, such as a browser, may never report a seek, so a seek holds its target until a
-- reading stamped after it arrives.
--
-- `system.monotonic` ticks once a second, so the clock and bar advance in whole seconds.
media.position = computed({ media.selected, mantle.clock, seek }, function(player, system, sought)
    if not player then
        return -1
    end
    local position, at = player.position, player.position_updated_at / 1e6
    if sought.id == player.id and sought.at > at then
        position, at = sought.position, sought.at
    end
    -- `nil` is "never answered": `-1` draws `--:--`, not a confident `0:00`.
    if position == nil then
        return -1
    end
    if player.play_state == "playing" then
        local rate = player.rate > 0 and player.rate or 1
        position = position + math.max(0, system.monotonic - at) * rate * 1e6
    end
    -- A `nil` length is a stream, which has no end to clamp to.
    local length = player.length
    return length and length > 0 and math.min(position, length) or position
end, -1)

function media.seek(player, target)
    -- A `SetPosition` briefly costs this browser its length metadata, so skip a no-op drag.
    if math.abs(target - media.position:get()) < 5000 then
        return
    end
    seek:set({ id = player.id, position = target, at = mantle.clock:now() })
    mantle.mpris:seek(player.id, target)
end

local STREAM_FIELDS = { "binary", "process_name", "name", "icon" }

-- Whether any of a stream's own names is in `names`.
local function named(app, names)
    return util.find(STREAM_FIELDS, function(field) return app[field] and names[app[field]:lower()] end) ~= nil
end

-- A player's own process owns its streams. Name matching is the fallback: Chromium plays from a
-- utility process, and a sandboxed app's streams report a pid from inside its sandbox.
media.streams = computed({ media.selected, mantle.audio }, function(player, audio)
    if not player then
        return {}
    end
    local playback = util.filter(audio.apps, function(app) return not app.recording end)
    local own = util.filter(playback, function(app) return app.pid == player.pid end)
    if #own == 0 then
        local names = {}
        for _, name in ipairs({ player.desktop_entry, player.id:match("^[^.]+"), player.identity }) do
            if name ~= "" then
                names[name:lower()] = true
            end
        end
        own = util.filter(playback, function(app) return named(app, names) end)
    end
    -- A browser publishes one player for every tab; the playing tab's stream names its title.
    local playing = util.filter(own, function(app)
        return player.title ~= "" and app.media_name and app.media_name:find(player.title, 1, true)
    end)
    return #playing > 0 and playing or own
end, {})

action("media.control", function(command)
    local player = media.selected:get()
    if player then
        mantle.mpris:control(player.id, command)
    end
end)

return media

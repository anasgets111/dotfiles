-- The cover stands beside the track and its controls; what comes next and the player's own level
-- lie under both. `lib/media.lua` owns the chosen player and its play clock.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local cell = require("components.cell")
local glyph = require("components.glyph")
local menu = require("components.menu")
local slider = require("components.slider")
local tooltip = require("components.tooltip")
local panel_action_icon = require("components.panel_action_icon")
local panel_empty_state = require("components.panel_empty_state")
local panel_header = require("components.panel_header")
local panel_row = require("components.panel_row")
local section_list = require("components.section_list")
local icon_button = require("components.icon_button")
local disclosure = require("lib.disclosure")
local media = require("lib.media")
local actions = require("lib.actions")
local ui_state = require("lib.ui_state")
local cover_art = require("lib.cover_art")

local KIND = "media"
local NEXT_LOOP = { none = "playlist", playlist = "track", track = "none" }

local selected = media.selected

-- Minutes and zero-padded seconds, and never a negative or a fabricated zero for the `nil` a
-- stream reports or the `-1` of `media.position`.
local function clock(microseconds)
    if microseconds == nil or microseconds < 0 then
        return "--:--"
    end
    return util.clock(microseconds / 1000000)
end

local has_player = selected:map(function(player)
    return player ~= false
end)

-- `identity` is the empty-string sentinel, so fallbacks test `""`, not a plain `or` chain.
local function first_nonempty(...)
    for index = 1, select("#", ...) do
        local candidate = select(index, ...)
        if candidate and candidate ~= "" then
            return candidate
        end
    end
    return ""
end

-- The app's name as Sound has it, before the player's own. "mpv Media Player" is mpv: the chooser is narrow.
local function player_name(player, applications)
    local app = util.app_entry(applications, player.desktop_entry)
    local name = first_nonempty(app and app.name, player.identity, player.desktop_entry, player.id:match("^[^.]+"))
    return (name:gsub("%s+[Mm]edia [Pp]layer$", ""))
end

local selected_name = computed({ selected, mantle.applications }, function(player, applications)
    return player and player_name(player, applications) or ""
end, "")

-- A player without `LoopStatus`, such as a browser, ignores shuffle too. The buttons stay, dimmed,
-- so the row keeps one shape across players.
local no_modes = selected:map(function(player)
    return not (player and player.loop_status ~= nil)
end)

-- One level for the player across all its streams: a browser opens one per tab.
local volume = media.streams:map(function(streams)
    local stream = streams[1]
    return stream and { level = stream.volume, muted = stream.muted } or false
end)

-- What a drag holds, by the slider's name.
local volume_held = state("media_volume", -1)
local seek_held = state("media_seek", -1)

local queue_open = disclosure.state("media_queue_open", false)

local current_track_id = selected:map(function(player)
    return player and player.track_list.current_track or ""
end)

local tracks = selected:map(function(player)
    if not player then
        return {}
    end
    local key_of = util.unique_keys()
    return util.map(player.track_list.tracks, function(track)
        return { id = track.id, key = key_of(track.id), title = track.title, artist = track.artist }
    end)
end)

-- The playing track's place in the list, 0 for none.
local playing_at = computed({ tracks, current_track_id }, function(list, id)
    for index, track in ipairs(list) do
        if track.id == id then return index end
    end
    return 0
end)

-- On the playing track, with the end of the one before it above.
queue_open:on_change(function(open)
    if not open then return end
    scroll("media_queue"):scroll_to(math.max(0, (playing_at:get() - 1) * theme.control.lg - theme.list_peek))
end)

local next_title = computed({ tracks, playing_at }, function(list, at)
    local coming = at > 0 and list[at + 1]
    return coming and first_nonempty(coming.title, "Unknown track") or ""
end)

local function with_player(fn)
    return function()
        local player = selected:get()
        if player then fn(player) end
    end
end

-- One of the round controls beside play; the outer two are quieter and sit on the panel's edges.
local function control(slot, icon, run, opts)
    local outer, active = opts.outer, opts.active or false
    local side = theme.control.lg
    local button = icon_button(icon, with_player(run), {
        slot = slot,
        accessible_name = opts.name,
        size = side,
        icon_size = outer and theme.icon.md or theme.icon.xl,
        background = theme.CLEAR,
        background_hover = theme.FILL_HOVER,
        foreground = util.choose(active, theme.ACCENT, outer and theme.DIM or theme.FG),
        disabled = opts.disabled,
    })
    button.margin = outer and { [outer] = -theme.spacing.md } or nil
    return button
end

local play_disabled = selected:map(function(player)
    if not player then
        return true
    end
    return (player.play_state == "playing" and not player.can_pause) or
        (player.play_state ~= "playing" and not player.can_play)
end)

local playing = selected:map(function(player) return player ~= false and player.play_state == "playing" end)

local cover_load = image_status("media-cover")
local cover = rect {
    width = theme.media_cover_size,
    height = theme.media_cover_size,
    align_v = "center",
    radius = theme.radius.md,
    background = theme.FILL,
    clip = "rounded",
    children = {
        -- Gone once a cover lands: the panel fades in, and the note would show through the picture.
        glyph(icons.media, theme.DIM, theme.icon.xxl, {
            align = "center",
            align_v = "center",
            visible = cover_load:map(function(load) return load.state ~= "ready" end),
        }),
        image {
            id = "media-cover",
            source = cover_art.path,
            status = cover_load,
            fit = "cover",
            -- An inline decode would stall the frame that opens the card.
            async = true,
            -- The next cover replaces this one, with no blank square between.
            retain = true,
            width = "fill",
            height = "fill",
        },
    },
}

local several = mantle.mpris:map(function(mpris) return #mpris.players > 1 end, false)

local switch_hover = hover("media-switch")
local switch = row {
    height = theme.control.sm,
    padding = { left = theme.spacing.sm, right = theme.spacing.xs },
    spacing = theme.spacing.xs,
    radius = theme.radius.sm,
    hover = switch_hover,
    background = util.choose(switch_hover, theme.FILL_HOVER, theme.FILL),
    animate = { background = theme.motion.hover },
    accessible_name = "Choose a player",
    visible = several,
    on_click = function(rect, button)
        if button ~= "left" then return end
        local current = selected:get()
        menu.toggle(rect, {
            id = "media-player",
            title = "Control",
            options = util.map((mantle.mpris:get() or {}).players, function(player)
                return {
                    label = player_name(player, mantle.applications:get()),
                    detail = util.humanize(player.play_state),
                    active = current and player.id == current.id,
                    run = function() media.choose(player.id) end,
                }
            end),
        })
    end,
    children = {
        cell(selected_name, theme.FG, theme.font.sm,
            { max_width = theme.control.lg * 2 + theme.spacing.xl, align_v = "center" }),
        glyph(icons.chevron_down, theme.DIM, theme.icon.sm, { align_v = "center" }),
    },
}

local raise = panel_action_icon(icons.raise, with_player(function(player) mantle.mpris:raise(player.id) end), {
    slot = "media-raise",
    visible = selected:map(function(player) return player ~= false and player.can_raise end),
})
raise.align_v = "start"
-- The glyph's stroke, not its ground, ends at the panel's edge.
raise.margin = { right = -theme.spacing.xs }

-- An empty title is normal between tracks, not a failure.
local title = cell(util.name(computed({ selected, selected_name }, function(player, name)
    return first_nonempty(player and player.title, name, "Unknown track")
end, "")), theme.FG, theme.font.lg, { bold = true, width = "fill", wrap = "word", max_lines = 2 })

-- The player's name stands in for an artist only where neither the title nor the chooser says it.
local credit = computed({ selected, several, selected_name }, function(player, many, name)
    if not player then return "" end
    if player.artist ~= "" and player.album ~= "" then
        return player.artist .. ", " .. player.album
    end
    return first_nonempty(player.artist, player.album, not many and player.title ~= "" and name)
end, "")
local credited = credit:map(function(text) return text ~= "" end)
local app_icon = icon {
    name = computed({ selected, mantle.applications }, function(player, applications)
        local entry = player and util.app_entry(applications, player.desktop_entry)
        return { entry and entry.icon or player and player.desktop_entry or "", "multimedia-player" }
    end, { "multimedia-player" }),
    size = theme.icon.sm,
    align_v = "center",
}
local artist = cell(util.name(credit), theme.DIM, theme.font.sm,
    { width = "fill", align_v = "center", visible = credited })

-- The chooser stands here, not on the title's line, to leave the title its room.
local credit_line = row {
    width = "fill",
    min_height = theme.icon.lg,
    spacing = theme.spacing.sm,
    align_v = "center",
    visible = computed({ credited, several }, function(named, many) return named or many end),
    children = { app_icon, artist, switch },
}

local track = row {
    width = "fill",
    spacing = theme.spacing.md,
    children = {
        -- In the place of a cover, small.
        rect {
            width = theme.media_note_size,
            height = theme.media_note_size,
            radius = theme.radius.md,
            background = theme.FILL,
            visible = util.choose(cover_art.expected, false, true),
            children = { glyph(icons.media, theme.DIM, theme.icon.xl, { align = "center", align_v = "center" }) },
        },
        column {
            width = "fill",
            align_v = "center",
            spacing = theme.spacing.xs,
            children = {
                row { width = "fill", spacing = theme.spacing.xs, children = { title, raise } },
                credit_line,
            },
        },
    },
}

local progress = column {
    width = "fill",
    margin = { top = theme.spacing.sm },
    children = {
        -- The level always shows; a player that cannot seek only refuses the pointer.
        rect { width = "fill", hittable = selected:map(function(player) return player ~= false and player.can_seek end), children = { slider {
            name = "media_seek",
            signal = media.position,
            read = function(microseconds)
                local player = selected:get()
                local length = player and player.length
                if not length or length <= 0 or microseconds < 0 then
                    return nil
                end
                return microseconds / length
            end,
            on_commit = function(fraction)
                local player = selected:get()
                -- `read` answered just before, so there is a player and a length.
                ---@cast player -false
                media.seek(player, math.floor(fraction * player.length))
            end,
            steps = 0,
            height = theme.control.sm,
            line = theme.meter_height,
            -- A stream reports a `nil` length, so it has no fraction to show.
            fill_visible = selected:map(function(player)
                return player ~= false and (player.length or 0) > 0
            end),
        } } },
        row {
            width = "fill",
            children = {
                cell(computed({ media.position, seek_held, selected }, function(position, held, player)
                    return clock(held >= 0 and player and player.length and held * player.length or position)
                end), theme.DIM, theme.font.xs, { width = "fill" }),
                cell(selected:map(function(player)
                    -- A stream has no length.
                    local live = player and (player.length or 0) <= 0 and player.play_state ~= "stopped"
                    return live and "Live" or clock(player and player.length or nil)
                end), theme.DIM, theme.font.xs),
            },
        },
    },
}

local gap = rect { width = "fill" }
local transport = row {
    width = "fill",
    margin = { top = theme.spacing.md },
    align_v = "center",
    children = {
        control("media-shuffle", icons.shuffle, function(player)
            mantle.mpris:set_shuffle(player.id, not player.shuffle)
        end, {
            name = "Shuffle",
            outer = "left",
            disabled = no_modes,
            active = selected:map(function(player) return player ~= false and player.shuffle end),
        }),
        gap,
        control("media-previous", icons.previous, function(player) mantle.mpris:control(player.id, "previous") end, {
            name = "Previous",
            disabled = selected:map(function(player) return not (player and player.can_go_previous) end),
        }),
        gap,
        icon_button(util.choose(playing, icons.pause, icons.play), nil, {
            slot = "media-playpause",
            accessible_name = util.choose(playing, "Pause", "Play"),
            size = theme.control.xl,
            icon_size = theme.icon.lg,
            filled = true,
            background = theme.ACCENT,
            disabled = play_disabled,
            on_buttons = {
                left = with_player(function(player)
                    if not play_disabled:get() then mantle.mpris:control(player.id, "play_pause") end
                end),
                right = with_player(function(player) mantle.mpris:control(player.id, "stop") end),
            },
        }),
        gap,
        control("media-next", icons.next, function(player) mantle.mpris:control(player.id, "next") end, {
            name = "Next",
            disabled = selected:map(function(player) return not (player and player.can_go_next) end),
        }),
        gap,
        control("media-loop", selected:map(function(player)
            return player and player.loop_status == "track" and icons.repeat_one or icons.repeat_all
        end), function(player)
            mantle.mpris:set_loop_status(player.id, NEXT_LOOP[player.loop_status] or "playlist")
        end, {
            name = "Repeat",
            outer = "right",
            disabled = no_modes,
            active = selected:map(function(player)
                return player ~= false and (player.loop_status == "track" or player.loop_status == "playlist")
            end),
        }),
    },
}

local up_next = panel_row {
    slot = "media-queue",
    title = "Up next",
    color = theme.DIM,
    value = next_title,
    value_color = theme.FG,
    height = theme.control.md,
    top = theme.spacing.sm,
    expanded = queue_open,
    foot = volume:map(function(found) return found == false end),
    visible = tracks:map(function(list) return #list > 1 end),
    details = section_list(tracks, "media_queue", function(track)
        local track_id = track.id
        return panel_row {
            slot = "media-track-" .. track.key,
            title = first_nonempty(track.title, "Unknown track"),
            note = track.artist,
            selected = current_track_id:map(function(id) return id == track_id end),
            on_activate = with_player(function(player)
                mantle.mpris:track_list_go_to(player.id, track_id)
            end),
        }
    end, { max_height = theme.control.lg * 3 + theme.list_peek }),
}

local muted = volume:map(function(level) return level and level.muted end)
local mute = icon_button(util.choose(muted, icons.vol_muted, icons.vol_high), function()
    local on = not muted:get()
    for _, stream in ipairs(media.streams:get()) do
        mantle.audio:set_app_muted(stream.id, on)
    end
end, {
    slot = "media-mute",
    accessible_name = util.choose(muted, "Unmute player", "Mute player"),
    size = theme.control.sm,
    radius = theme.radius.sm,
    filled = true,
    background = theme.CLEAR,
    background_hover = theme.FILL_HOVER,
    foreground = theme.FG,
})
-- The glyph, not its ground, sits on the panel's edge.
mute.margin = { left = -theme.spacing.xs }
local level = row {
    width = "fill",
    height = theme.control.lg,
    -- The panel's last line, whose own air is part of the room under it.
    margin = { top = theme.spacing.xs, bottom = -theme.spacing.md },
    spacing = theme.spacing.sm,
    align_v = "center",
    visible = volume:map(function(found) return found ~= false end),
    children = {
        mute,
        -- Only where nothing above has said it.
        cell(selected_name, theme.FG, theme.font.sm, {
            align_v = "center",
            max_width = theme.control.lg * 2,
            visible = computed({ selected, several, credit, selected_name }, function(player, many, text, name)
                return player ~= false and not many and player.title ~= "" and text ~= name
            end),
        }),
        slider {
            name = "media_volume",
            accessible_name = "Player volume",
            signal = volume,
            read = function(now)
                return now and now.level
            end,
            on_commit = function(value)
                for _, stream in ipairs(media.streams:get()) do
                    mantle.audio:set_app_volume(stream.id, value)
                    if stream.muted then mantle.audio:set_app_muted(stream.id, false) end
                end
            end,
            max = 100,
            steps = 20,
            width = "fill",
            height = theme.control.sm,
            line = theme.meter_height,
            align_v = "center",
            color = util.choose(muted, theme.with_opacity(theme.DIM, theme.opacity.disabled), theme.FG),
        },
        cell(computed({ volume, volume_held }, function(now, held)
            if held < 0 and now and now.muted then return "Muted" end
            local value = held >= 0 and held or now and now.level
            return value and string.format("%d%%", math.floor(value + 0.5)) or "--"
        end), theme.DIM, theme.font.sm, { width = theme.control.lg + theme.spacing.xs, align = "end", align_v = "center" }),
    },
}

local controls = column { width = "fill", align_v = "center", children = { track, progress, transport } }
local player = row {
    width = "fill",
    spacing = theme.spacing.lg,
    children = cover_art.expected:map(function(art) return art and { cover, controls } or { controls } end),
}

local body = {
    column {
        width = "fill",
        visible = has_player,
        children = { player, up_next, level },
    },
    column {
        width = "fill",
        visible = util.choose(has_player, false, true),
        children = {
            panel_header { title = "Media" },
            panel_empty_state("Nothing playing", true, { icon = icons.media, bottom = theme.spacing.lg }),
        },
    },
}

actions.add {
    id = "music",
    name = "Music",
    icon = icons.music_note,
    group = "",
    at = 4,
    kind = "panel",
    words = "media, song, play, pause",
    visible = has_player,
    run = function() ui_state.open_from_bar(KIND) end,
}

return {
    kind = KIND,
    has_player = has_player,
    playing = playing,
    width = theme.media_panel_width,
    -- Escape closes the menu of players.
    keyboard = "on_demand",
    body = body,
    spacing = 0,
    tooltips = { tooltip({
        slot = "media-playpause",
        in_panel = true,
        text = util.choose(playing, "Pause", "Play"),
        detail = selected:map(function(player)
            return player and player.play_state ~= "stopped" and "Right-click to stop" or ""
        end),
    }) },
}

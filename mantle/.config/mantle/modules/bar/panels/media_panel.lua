-- The cover leads and tints the glass, then the track, its controls, what comes next and the player's own
-- level. `lib/media.lua` owns the chosen player and its play clock; controls disable from `PlayerState`'s flags.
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
local ui_state = require("lib.ui_state")
local panel_row = require("components.panel_row")
local section_list = require("components.section_list")
local icon_button = require("components.icon_button")
local disclosure = require("lib.disclosure")
local media = require("lib.media")
local cover_art = require("lib.cover_art")
local store = require("lib.store")

local KIND = "media"
local COVER = theme.panel_width - 2 * theme.spacing.lg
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

local function player_name(player)
    return first_nonempty(player.identity, player.desktop_entry, player.id:match("^[^.]+"))
end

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

local volume_held = state("media_volume", -1)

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

local next_title = computed({ tracks, current_track_id }, function(list, id)
    for index, track in ipairs(list) do
        if track.id == id then return list[index + 1] and first_nonempty(list[index + 1].title, "Unknown track") or "" end
    end
    return ""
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

local cover = rect {
    width = "fill",
    -- A player that names no cover gets a strip, not a big empty square.
    height = util.choose(cover_art.expected, COVER, theme.tile_tall),
    animate = { height = theme.motion.resize },
    radius = theme.radius.md,
    background = theme.FILL,
    clip = "rounded",
    children = {
        -- An empty `image.source` draws nothing, so the note shows until a cover lands.
        glyph(icons.media, theme.DIM, theme.icon.xxl, { align = "center", align_v = "center" }),
        image {
            source = cover_art.path,
            fit = "cover",
            -- An inline decode would stall the frame that opens the card.
            async = true,
            width = "fill",
            height = "fill",
        },
    },
}

local switch_hover = hover("media-switch")
local switch = row {
    height = theme.control.sm,
    max_width = theme.control.lg * 3 + theme.spacing.xl,
    padding = { left = theme.spacing.sm, right = theme.spacing.xs },
    spacing = theme.spacing.xs,
    radius = theme.radius.sm,
    hover = switch_hover,
    background = util.choose(switch_hover, theme.FILL_HOVER, theme.FILL),
    animate = { background = theme.motion.hover },
    accessible_name = "Choose a player",
    visible = mantle.mpris:map(function(mpris) return #mpris.players > 1 end, false),
    on_click = function(rect, button)
        if button ~= "left" then return end
        local current = selected:get()
        menu.toggle(rect, {
            id = "media-player",
            title = "Control",
            options = util.map((mantle.mpris:get() or {}).players, function(player)
                return {
                    label = player_name(player),
                    detail = util.humanize(player.play_state),
                    active = current and player.id == current.id,
                    run = function() media.choose(player.id) end,
                }
            end),
        })
    end,
    children = {
        cell(selected:map(function(player) return player and player_name(player) or "" end), theme.FG, theme.font.sm,
            { align_v = "center" }),
        glyph(icons.chevron_down, theme.DIM, theme.icon.sm, { align_v = "center" }),
    },
}

-- Glyphs whose stroke, not their ground, ends at the panel's edge.
local function edge(button, align_v)
    button.align_v = align_v
    button.margin = { right = -theme.spacing.xs }
    return button
end

local raise = edge(panel_action_icon(icons.raise, with_player(function(player) mantle.mpris:raise(player.id) end), {
    slot = "media-raise",
    visible = selected:map(function(player) return player ~= false and player.can_raise end),
}), "start")
-- Swaps the bar's visualizer; the glyph names the one a click switches to.
local visualizer = edge(panel_action_icon(store.media_visualizer:map(function(kind)
    return kind == "bars" and icons.waveform or icons.chart_bar
end), function()
    store:set("media_visualizer", store.media_visualizer:get() == "bars" and "wave" or "bars")
end, { slot = "media-visualizer" }), "center")

local title = row {
    width = "fill",
    margin = { top = theme.spacing.lg },
    spacing = theme.spacing.xs,
    children = {
        -- An empty title is normal between tracks, not a failure.
        cell(util.label(selected, function(player)
            return first_nonempty(player and player.title, player and player.identity, "Unknown track")
        end), theme.FG, theme.font.lg, { bold = true, width = "fill", wrap = "word", max_lines = 2 }),
        switch,
        raise,
    },
}

local artist = row {
    width = "fill",
    height = theme.icon.lg,
    margin = { top = theme.spacing.xs },
    spacing = theme.spacing.sm,
    align_v = "center",
    children = {
        icon {
            name = computed({ selected, mantle.applications }, function(player, applications)
                local entry = player and util.app_entry(applications, player.desktop_entry)
                return { entry and entry.icon or player and player.desktop_entry or "", "multimedia-player" }
            end, { "multimedia-player" }),
            size = theme.icon.sm,
            align_v = "center",
        },
        cell(util.label(selected, function(player)
            if player and player.artist ~= "" and player.album ~= "" then
                return player.artist .. ", " .. player.album
            end
            return player and first_nonempty(player.artist, player.album, player_name(player)) or ""
        end), theme.DIM, theme.font.sm, { width = "fill", align_v = "center" }),
        visualizer,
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
                cell(media.position:map(clock), theme.DIM, theme.font.xs, { width = "fill" }),
                cell(selected:map(function(player)
                    return clock(player and player.length or nil)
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
            state = "on",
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
    visible = tracks:map(function(list) return #list > 0 end),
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
local level = row {
    width = "fill",
    height = theme.control.lg,
    margin = { top = theme.spacing.xs },
    spacing = theme.spacing.sm,
    align_v = "center",
    visible = volume:map(function(found) return found ~= false end),
    children = {
        icon_button(util.choose(muted, icons.vol_muted, icons.vol_high), function()
            local on = not muted:get()
            for _, stream in ipairs(media.streams:get()) do
                mantle.audio:set_app_muted(stream.id, on)
            end
        end, {
            slot = "media-mute",
            accessible_name = util.choose(muted, "Unmute player", "Mute player"),
            size = theme.control.sm,
            radius = theme.radius.sm,
            state = "on",
            background = theme.CLEAR,
            background_hover = theme.FILL_HOVER,
            foreground = util.choose(muted, theme.RED, theme.FG),
        }),
        cell(selected:map(function(player) return player and player_name(player) or "" end), theme.FG, theme.font.sm,
            { align_v = "center", max_width = theme.control.lg * 2 }),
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

local body = {
    column {
        width = "fill",
        visible = has_player,
        children = { cover, title, artist, progress, transport, up_next, level },
    },
    panel_empty_state("Nothing playing", util.choose(has_player, false, true), { icon = icons.media }),
}

local media_hover = state("media_hover", { trigger = false, panel = false })
local media_close_timer

local function set_hover(region, inside)
    media_hover:set(util.with(media_hover:get(), region, inside == true))
    local media_open = ui_state.panel_is(KIND)
    if media_close_timer and (inside or media_open) then
        media_close_timer:cancel()
        media_close_timer = nil
    end
    if inside or not media_open then
        return
    end
    media_close_timer = timer(theme.animation_slow_ms, function()
        media_close_timer = nil
        -- A slider dragged past the edge keeps the panel until it is released.
        if state("media_seek_dragging", false):get() or state("media_volume_dragging", false):get() then
            return set_hover(region, false)
        end
        local hovered = media_hover:get()
        if not hovered.trigger and not hovered.panel and ui_state.panel_is(KIND) then
            -- The menu of players hangs over the panel's edge.
            if menu.is_open:get() then return set_hover(region, false) end
            ui_state.close_panel()
        end
    end)
end

return {
    kind = KIND,
    glass = cover_art.glass,
    -- Escape closes the menu of players.
    keyboard = "on_demand",
    hover = hover("media_panel"),
    on_hover = function(is_hovered) set_hover("panel", is_hovered) end,
    set_hover = set_hover,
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

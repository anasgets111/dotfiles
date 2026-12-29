-- The centre of the bar: the track while one plays, else the focused window's icon and title, with a note after it
-- while a track is paused.
-- `workspaces` carries no window list, but `active_client` is in every snapshot.
local theme = require("config.theme")
local util = require("lib.util")
local icons = require("config.icons")
local cell = require("components.cell")
local glyph = require("components.glyph")
local media = require("lib.media")

-- This node is anchored unconditionally; hiding it moves the midpoint when the last window closed.
local NOTHING = { key = "desktop", icon = "", title = "Desktop" }

-- A panel taking the keyboard, and giving it back, leaves no window focused for a moment. The last one stays
-- named meanwhile.
local focused = mantle.workspaces:map(function(workspaces) return workspaces.active_client or false end, false)
local focused_before = delay(focused, theme.animation_slow_ms)

-- The client is `false` whenever nothing holds focus. A splash or a freshly mapped terminal sets no
-- title, so it captions as its desktop entry's name, then its raw `app_id`.
local caption = computed({ mantle.applications, focused, focused_before, media.selected },
    function(applications, now, before, player)
        if player and player.play_state == "playing" then
            local entry = util.app_entry(applications, player.desktop_entry)
            return {
                key = player.id,
                icon = entry and entry.icon or "audio-x-generic",
                title = player.title ~= "" and player.title or entry and entry.name or player.identity,
            }
        end
        local client = now or before
        if not client then
            return NOTHING
        end
        local entry = util.app_entry(applications, client.app_id)
        return {
            key = client.app_id,
            icon = entry and entry.icon or "application-x-executable",
            title = client.title ~= "" and client.title or entry and entry.name or client.app_id,
        }
    end, NOTHING)

local icon_name = caption:map(function(shown) return shown.icon end)
local title = caption:map(function(shown) return shown.title end)
local paused = media.selected:map(function(player) return player ~= false and player.play_state == "paused" end)
local key_of_caption = caption:map(function(shown) return shown.key end)

local content = geometry("active_window")
local function swap(from) return { duration = theme.animation_fast_ms, easing = "out_cubic", from = from } end

-- Keyed by app or player: a focus change swaps captions; a title change only resizes the box, which clips both.
return rect {
    width = content:map(function(rect) return rect.width end),
    height = theme.item_height,
    align_h = "center",
    align_v = "center",
    clip = "box",
    animate = { width = theme.spring_tracking },
    children = key_of_caption:map(function(key)
        return { row {
            id = key,
            geometry = content,
            height = "fill",
            align_v = "center",
            spacing = theme.spacing.sm,
            opacity = 1,
            translate = { y = 0 },
            animate = {
                opacity = swap(0),
                translate = swap({ y = theme.spacing.sm }),
                exit = { duration = theme.animation_fast_ms, easing = "in_quad", opacity = 0, translate = { y = -theme.spacing.sm } },
            },
            children = {
                key == NOTHING.key and glyph(icons.display, theme.FG, theme.bar_title_icon, { align_v = "center" })
                or icon { name = icon_name, size = theme.bar_title_icon, align_v = "center" },
                cell(title, theme.FG, theme.font.sm, { bold = true, max_width = theme.title_width, align_v = "center" }),
                glyph(icons.music_note, theme.DIM, theme.icon.sm, { align_v = "center", visible = paused }),
            },
        } }
    end),
}

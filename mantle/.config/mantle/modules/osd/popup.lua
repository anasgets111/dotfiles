-- One card for what `modules/osd/service.lua` reports: a level as a slab with its glyph inside and the number
-- beside it, or a glyph and words. It lingers so the fade-out plays before the unmap.
local theme = require("config.theme")
local util = require("lib.util")
local glyph = require("components.glyph")
local cell = require("components.cell")
local level_tick = require("components.level_tick")
local osd = require("modules.osd.service")

local RISE, FALL = theme.motion.open, theme.motion.close
local SLIDE = theme.spacing.md

local FILLED = { font_variations = theme.symbol_axes.filled, align_v = "center" }
local entry_glyph = osd.entry:map(function(entry) return entry.glyph end)
local text = osd.entry:map(function(entry) return entry.text or "" end)
local is_level = osd.entry:map(function(entry) return entry.level ~= nil end)
local past_full = osd.entry:map(function(entry) return (entry.level or 0) > 100 end)
local fill_color = osd.entry:map(function(entry)
    return entry.color or (entry.level or 0) > 100 and theme.PEACH or
        theme.FG
end)
local share = osd.entry:map(function(entry) return (entry.level or 0) / (entry.max or 100) end)

-- The glyph's room, then the level over the rest, so every step moves the edge. Nothing at zero.
local PAD = theme.spacing.xs + 1
local LEAST = (PAD * 2 + theme.icon.md) / (theme.osd_width - theme.spacing.md * 3 - theme.osd_value_width)
local function edge(filled) return LEAST + filled * (1 - LEAST) end

local slab = rect {
    width = "fill",
    height = theme.control.sm,
    align_v = "center",
    radius = theme.radius.sm,
    clip = "rounded",
    background = theme.TRACK,
    children = {
        rect {
            width = share:map(function(filled) return util.percent(filled > 0 and edge(filled) or 0) end),
            height = "fill",
            radius = theme.radius.sm,
            background = fill_color,
            -- A held key retargets every few frames: a spring keeps its speed where an ease starts over.
            animate = osd.entry:map(function(entry) return entry.glides and { width = theme.spring_tracking } or {} end),
        },
        level_tick(osd.entry:map(function(entry) return entry.max and edge(100 / entry.max) end), past_full),
        row {
            height = "fill",
            padding = { left = PAD },
            -- On the fill, or on the track at zero.
            children = { glyph(entry_glyph, computed({ share, fill_color }, function(filled, color)
                return filled <= 0 and theme.FG or theme.text_contrast(color, theme.BG, theme.FG)
            end), theme.icon.md, FILLED) },
        },
    },
}

local level_row = row {
    width = theme.osd_width,
    height = "fill",
    spacing = theme.spacing.md,
    padding = { left = theme.spacing.md, right = theme.spacing.md },
    visible = is_level,
    children = {
        slab,
        cell(text, osd.entry:map(function(entry)
                return (entry.level or 0) > 100 and not entry.color and theme.PEACH or
                    theme.FG
            end),
            theme.font.sm, { bold = true, width = theme.osd_value_width, align = "end", align_v = "center" }),
    },
}

local fact_row = row {
    height = "fill",
    spacing = theme.spacing.sm,
    padding = { left = theme.spacing.lg, right = theme.spacing.lg },
    visible = util.choose(is_level, false, true),
    children = { glyph(entry_glyph, fill_color, theme.icon.lg, FILLED), cell(text, theme.FG, theme.font.sm,
        { bold = true, align_v = "center", max_width = theme.title_width }) },
}

return panel {
    id = "osd",
    -- One instance, on the output the compositor picks at each show.
    output = "active",
    layer = "overlay",
    -- Spans the output, so a new entry's width never resizes the surface: Hyprland draws one frame
    -- of a shrunk content-sized layer at its old centre, leaving a sliver past the card's edge.
    anchor = { bottom = true, left = true, right = true },
    -- `SLIDE` taller and that much lower, so the rise stays inside the surface that clips it.
    margin = { bottom = theme.spacing.xl - SLIDE },
    height = theme.osd_height + SLIDE,
    visible = util.linger(osd.visible, FALL.duration),
    child = column {
        -- It lands on what the pointer rests on, such as a video's controls.
        hittable = false,
        height = theme.osd_height,
        align_h = "center",
        -- Cuts the outgoing layout to the easing edge.
        clip = "rounded",
        -- `translate` is paint-only, so the card is solved once; easing `margin` re-ran the solver.
        translate = osd.visible:map(function(shown) return { y = shown and 0 or SLIDE } end),
        opacity = util.choose(osd.visible, 1, 0),
        animate = osd.visible:map(function(shown)
            local motion = shown and RISE or FALL
            return {
                opacity = { duration = motion.duration, from = 0 },
                translate = { duration = motion.duration, easing = motion.easing, from = { y = SLIDE } },
                width = theme.motion.resize,
            }
        end),
        background = theme.POP,
        radius = theme.radius.lg,
        children = { level_row, fact_row },
    },
}

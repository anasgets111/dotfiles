-- What every level in the Sound panel is made of: its live values, its track, and the row that holds a
-- mute, a name and a track.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local audio_lib = require("lib.audio")
local cell = require("components.cell")
local glyph = require("components.glyph")
local slider = require("components.slider")
local menu = require("components.menu")

local rows = {}

-- A row's name line, its slider and the room around both, so a list is cut between rows.
local TRACK = theme.icon.md
local NAME = theme.control.xs + 2
rows.HEIGHT = NAME + TRACK + 2 * theme.spacing.xs

function rows.percent(value)
    return value and string.format("%d%%", math.floor(value + 0.5)) or "--"
end

---@class LevelOpts
---@field key string Unique; names the held value and the hover slots.
---@field name string|Bound The spoken name.
---@field find fun(audio: AudioState?): { muted?: boolean, volume?: number }? The stream or device, off a fresh payload.
---@field set_volume fun(value: number)
---@field set_muted fun(muted: boolean)
---@field is_input? boolean Microphone glyphs, and moving the level leaves it muted: a scroll must not start listening.
---@field headroom? boolean Up to `audio_lib.MAX_VOLUME`, a second red fill past 100%.
---@field metered? integer|Signal The device id whose live level shows inside the fill.

--- The live side of one level: `muted`, `value` with a drag included, and `text`, "38%" or "Muted".
---@param opts LevelOpts
function rows.live(opts)
    local held = state("audio_pending_" .. opts.key, -1)
    local now = mantle.audio:map(function(audio)
        local entry = opts.find(audio)
        return { muted = entry ~= nil and entry.muted == true, volume = entry and entry.volume }
    end, { muted = false })
    return {
        muted = now:map(function(current) return current.muted end),
        value = computed({ held, now }, function(value, current) return value >= 0 and value or current.volume end),
        text = computed({ held, now }, function(value, current)
            return value < 0 and current.muted and "Muted" or rows.percent(value >= 0 and value or current.volume)
        end),
    }
end

function rows.toggle_mute(opts)
    local entry = opts.find(mantle.audio:get())
    if entry and entry.volume ~= nil then
        opts.set_muted(not entry.muted)
    end
end

--- The slider over the level, `shape` its own fields: a thin line in a row, a slab for the output.
---@param opts LevelOpts
---@param live table `rows.live`'s.
---@param shape table
function rows.track(opts, live, shape)
    local max = opts.headroom and audio_lib.MAX_VOLUME or 100
    local dim = theme.with_opacity(theme.DIM, theme.opacity.disabled)
    shape.name = "audio_pending_" .. opts.key
    shape.accessible_name = util.lift(opts.name, function(name) return name .. " volume" end)
    shape.signal = mantle.audio
    shape.read = function(audio)
        local entry = opts.find(audio)
        return entry and entry.volume
    end
    shape.on_commit = function(value)
        opts.set_volume(value)
        -- After the level, so an unmute is never heard at the old one.
        local entry = opts.find(mantle.audio:get())
        if entry and entry.muted and not opts.is_input then opts.set_muted(false) end
    end
    shape.max = max
    shape.steps = max / 5
    shape.split_at = opts.headroom and 100 or nil
    shape.color = util.choose(live.muted, dim, theme.FG)
    shape.over_color = util.choose(live.muted, theme.CLEAR, theme.RED)
    local children = { slider(shape) }
    if opts.metered then
        -- A 0.6 power spreads speech across the fill.
        -- ponytail: tuned on one headset mic; recalibrate against another device's speech peaks.
        local peak = computed({ mantle.audio_levels, live.value, live.muted, opts.metered },
            function(levels, value, muted, id)
                local level = not muted and util.find(levels.levels, function(found) return found.id == id end)
                return util.percent(math.min(1, (value or 0) / 100) * ((level and level.peak or 0) / 100) ^ 0.6)
            end, "0%")
        children[2] = rect {
            width = "fill",
            height = shape.line or "fill",
            align_v = "center",
            radius = shape.line and shape.line / 2 or theme.radius.sm,
            clip = "rounded",
            hittable = false,
            children = { rect {
                width = peak,
                height = "fill",
                background = shape.line and theme.ACCENT or theme.ACCENT_LIGHT,
                animate = { width = { duration = theme.animation_fast_ms, easing = "out_quad" } },
            } },
        }
    end
    return rect { width = "fill", children = children }
end

---@class LevelRowOpts: LevelOpts
---@field leading Node|string|Bound The app's own icon, or a glyph.
---@field title string|Bound
---@field note? string|Bound Dim words after the name.
---@field note_color? Color
---@field choices? fun(): { title: string, options: MenuOption[] } The menu a click on the name opens.
---@field choosable? boolean|Signal<boolean> Whether that menu has something to choose.

---@param opts LevelRowOpts
function rows.level_row(opts)
    local live = rows.live(opts)
    local mute_hover, name_hover = hover("audio-mute-" .. opts.key), hover("audio-name-" .. opts.key)
    local off = glyph(opts.is_input and icons.mic_muted or icons.vol_muted, theme.FG, theme.icon.lg,
        { align = "center", align_v = "center" })
    local leading = opts.leading
    local on = leading
    if type(leading) ~= "table" then
        ---@cast leading string|Bound
        on = glyph(leading, theme.FG, theme.icon.lg, { align = "center", align_v = "center" })
    end
    -- An app's own icon does not say it mutes: under the pointer it is a speaker.
    local row_hover = hover("audio-row-" .. opts.key)
    local mutes = type(leading) == "table" and
        glyph(opts.is_input and icons.mic or icons.vol_high, theme.FG, theme.icon.lg,
            { align = "center", align_v = "center" }) or on
    local choosable = opts.choosable or false
    local chevron = glyph(icons.chevron_down, theme.DIM, theme.icon.sm, { align_v = "center", visible = choosable })
    -- In line with `panel_row`'s.
    chevron.margin = { right = -theme.spacing.xs }
    return column {
        width = "fill",
        hover = row_hover,
        padding = { top = theme.spacing.xs, bottom = theme.spacing.xs },
        children = {
            row {
                width = "fill",
                height = NAME,
                spacing = theme.spacing.sm,
                align_v = "center",
                children = {
                    rect {
                        width = NAME,
                        height = NAME,
                        -- The icon, not its ground, sits on the panel's edge.
                        margin = { left = -3, right = 3 },
                        radius = theme.radius.sm,
                        hover = mute_hover,
                        background = util.choose(mute_hover, theme.FILL_HOVER, theme.CLEAR),
                        animate = { background = theme.motion.hover },
                        accessible_name = computed({ live.muted, opts.name }, function(muted, name)
                            return (muted and "Unmute " or "Mute ") .. name
                        end),
                        on_click = util.on_left(function() rows.toggle_mute(opts) end),
                        children = computed({ live.muted, row_hover }, function(muted, hot)
                            return { muted and off or hot and mutes or on }
                        end),
                    },
                    row {
                        width = "fill",
                        height = "fill",
                        -- The ground reaches past the words, as `panel_row`'s does.
                        margin = { left = -theme.spacing.sm, right = -theme.spacing.sm },
                        padding = { left = theme.spacing.sm, right = theme.spacing.sm },
                        spacing = theme.spacing.sm,
                        align_v = "center",
                        radius = theme.radius.sm,
                        hover = name_hover,
                        background = util.tint(choosable, name_hover)(theme.FILL_HOVER, theme.CLEAR, theme.CLEAR, theme.CLEAR),
                        animate = { background = theme.motion.hover },
                        cursor = util.choose(choosable, "pointer", "default"),
                        on_click = function(rect, button)
                            if button ~= "left" or not opts.choices then return end
                            local choices = opts.choices()
                            if #choices.options > 1 then
                                -- As wide as the panel's rows and under the level, which stays in sight.
                                local reach = NAME + theme.spacing.sm
                                menu.toggle({
                                    x = rect.x - reach,
                                    y = rect.y,
                                    width = rect.width + reach,
                                    height = rect.height +
                                        TRACK,
                                }, { id = opts.key, title = choices.title, options = choices.options })
                            end
                        end,
                        children = {
                            -- One text, so a long name cuts the note before it reaches the level.
                            cell({ { text = util.name(opts.title) }, {
                                text = util.lift(opts.note or "", function(note)
                                    return note ~= "" and "  " .. note or ""
                                end),
                                color = opts.note_color or theme.DIM,
                            } }, theme.FG, theme.font.sm, { width = "fill", align_v = "center" }),
                            cell(live.text, theme.DIM, theme.font.sm, { align = "end", align_v = "center" }),
                            chevron,
                        },
                    },
                },
            },
            rows.track(opts, live, { height = TRACK, line = theme.meter_height }),
        },
    }
end

return rows

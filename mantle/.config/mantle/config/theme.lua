-- Colour roles from the wallpaper (Material 3) or a preset in `config/colour_presets.lua`; Catppuccin Mocha until `lib/app_colours.lua` writes one.
-- Shared tokens live here because every `shell.lua` module reads them and no module owns them.
-- The module cache clears before each re-evaluation, so edits recolour the bar in place.
local presets = require("config.colour_presets")

local theme = {}

-- `s(base)` scales non-colour tokens from 1080p values, read once during evaluation from the first
-- output. `mantle.screens` is the only signal available then; every other
-- capability reads `nil` until its first snapshot. Logical pixels, so a 3840x2160 panel at scale 2
-- arrives as 1080 and `screen.scale` is not a second divisor.
--
-- ponytail: hotplug is not followed, since tokens are numbers baked into node maps at evaluation.
-- Upgrade `s()` to return a signal, which consumers already accept, when a second monitor matters.
local SCREEN = mantle.screens:get()[1] or {}

-- 1080p is this config's design height, so an evaluation with no screens measures the live bar.
local MAIN_WIDTH = SCREEN.width or 1920
local MAIN_HEIGHT = SCREEN.height or 1080

local SCALE = math.max(0.75, math.min(1.4, 0.9 + ((MAIN_HEIGHT - 1080) / 360) * 0.1))

-- `min` is a small-screen floor, not a default. A 10px label at 0.75 is 8px and legible, and an 8px
-- icon becomes an illegible 6px smudge.
local function s(base, min)
    return math.max(min or 0, math.floor(base * SCALE + 0.5))
end

-- Surface geometry, shared so a module and its opener cannot disagree.
theme.bar_height = s(42, 28)

-- A box centred in another is sharp only when both sizes are odd or both even: `other` is the box around it, or
-- the one inside it.
local function match(other, base, min)
    local size = s(base, min)
    return size + (other - size) % 2
end
local function in_bar(base, min) return match(theme.bar_height, base, min) end

-- Colour helpers speak the engine's `#RRGGBB`/`#RRGGBBAA` strings, so results feed `background`.
-- `channels` gives red, green and blue bytes plus alpha as a fraction; missing alpha means opaque.
local function channels(hex)
    local digits = hex:gsub("^#", "")
    return tonumber(digits:sub(1, 2), 16) or 0, tonumber(digits:sub(3, 4), 16) or 0, tonumber(digits:sub(5, 6), 16) or 0,
        (tonumber(digits:sub(7, 8), 16) or 255) / 255
end

-- A shader `vec4` uniform, premultiplied as the engine's output expects.
function theme.rgba(hex)
    local r, g, b, a = channels(hex)
    return { r / 255 * a, g / 255 * a, b / 255 * a, a }
end

-- Replaces rather than multiplies alpha; otherwise
-- `with_opacity(GLASS, 0.5)` would differ from `with_opacity(BG, 0.5)`.
function theme.with_opacity(hex, alpha)
    local r, g, b = channels(hex)
    return string.format("#%02x%02x%02x%02x", r, g, b, math.floor(math.max(0, math.min(1, alpha)) * 255 + 0.5))
end

-- Linear blend of `from` toward `to`. HSV is unnecessary for these small steps. `from`'s alpha is
-- kept, so a translucent ground lifts without turning opaque.
function theme.mix(from, to, amount)
    local r, g, b, alpha = channels(from)
    local tr, tg, tb = channels(to)
    local function mix(channel, target)
        return math.floor(channel + (target - channel) * amount + 0.5)
    end
    return string.format("#%02x%02x%02x%02x", mix(r, tr), mix(g, tg), mix(b, tb), math.floor(alpha * 255 + 0.5))
end

-- Toward white, like `Qt.lighter`.
local function lighten(hex, amount)
    return theme.mix(hex, "#ffffff", amount)
end

-- The ink with the higher WCAG contrast on `hex`, compositing a translucent `hex` over `BG` first.
-- Alone, the swatch reads a light purple at 45% as bright, yet it reaches the screen dark.
-- `dark_text` and `light_text` replace black and white, so a scheme's own inks can stand in.
-- A `CLEAR` ground is a flat bar item, which sits on the capsule's glass.
function theme.text_contrast(hex, dark_text, light_text)
    hex = hex == theme.CLEAR and theme.FILL or hex
    dark_text, light_text = dark_text or "#000000ff", light_text or "#ffffffff"
    local function luminance(r, g, b)
        local function linear(byte)
            local c = byte / 255
            return c <= 0.04045 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4
        end
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    end
    local r, g, b, mix = channels(hex)
    if mix < 1 then
        local gr, gg, gb = channels(theme.BG)
        r, g, b = r * mix + gr * (1 - mix), g * mix + gg * (1 - mix), b * mix + gb * (1 - mix)
    end
    local fill = luminance(r, g, b)
    local function ratio(ink)
        local own = luminance(channels(ink))
        return (math.max(own, fill) + 0.05) / (math.min(own, fill) + 0.05)
    end
    return ratio(dark_text) >= ratio(light_text) and dark_text or light_text
end

-- A line's height in whole pixels, or what is under it lands between two. Small text breathes, a big number sits tight.
function theme.line_height(size)
    local leading = size >= theme.font.xxl and 1.1 or size >= theme.font.xl and 1.2 or size >= theme.font.lg and 1.3 or
        1.375
    return math.floor(size * leading + 0.5)
end

-- The hover ground for any `background`: glass and clear take glass's tint, anything else the 0.16 lift.
function theme.hover(color)
    return (color == theme.FILL or color == theme.CLEAR) and theme.FILL_HOVER
        or lighten(color, 0.16)
end

-- `opacity` multiplies down the subtree, so dimming a control is one property, not a colour per part.
theme.opacity = {
    subtle   = 0.15,
    light    = 0.25,
    medium   = 0.35,
    disabled = 0.5,
    muted    = 0.7,
    glass    = 0.81,
}

-- Light mode caps a text colour at tone 55: Latte's yellow, peach and green read under 3:1 on a light
-- ground, tone 55 reads 3.5:1. Anything already dark enough keeps its exact hex.
local function readable(hex, dark)
    local hct = palette.hct(hex)
    if dark or hct.tone <= 55 then
        return hex
    end
    return palette.from_hct { hue = hct.hue, chroma = hct.chroma, tone = 55 }
end

---Material 3 roles for `seed`, plus Catppuccin's status colours pulled toward it, so red still reads as
---red. `lib/app_colours.lua` fills `templates/` from the same roles, so the shell and apps agree.
---@param seed string `#RRGGBB`
---@param dark boolean
---@param variant? string A `palette.scheme` variant, default "tonal_spot".
---@param contrast? number -1 to 1, default 0.
---@return table<string, string>
function theme.roles(seed, dark, variant, contrast)
    local roles = palette.scheme(seed, { dark = dark, variant = variant, contrast = contrast }) --[[@as table<string, string>]]
    local status = presets.catppuccin[dark and "dark" or "light"]
    for _, name in ipairs({ "red", "peach", "yellow", "green", "teal", "blue" }) do
        roles[name] = readable(palette.harmonize(status[name], seed), dark)
    end
    return roles
end

---The same roles from a `config/colour_presets.lua` palette and one of its accent names; an unknown
---preset is Catppuccin and an unknown accent the preset's own.
---@param name string
---@param dark boolean
---@param accent string
---@return table<string, string>
function theme.preset_roles(name, dark, accent)
    local preset = presets[name] or presets.catppuccin
    local p = preset[dark and "dark" or "light"]
    local primary = readable(p[accent] or p[preset.default_accent], dark)
    local hct = palette.hct(primary)
    return {
        primary = primary,
        -- A light accent (Latte's yellow) takes dark text in either mode.
        on_primary = theme.text_contrast(primary, dark and p.base or p.text, dark and p.text or p.base),
        -- No palette has one: the accent at Material's container tones, so mentions stay tinted.
        primary_container = palette.from_hct { hue = hct.hue, chroma = hct.chroma, tone = dark and 30 or 90 },
        on_primary_container = palette.from_hct { hue = hct.hue, chroma = hct.chroma, tone = dark and 90 or 10 },
        -- Blue is the accent in Tokyo Night, so it cannot also be the second colour.
        secondary = readable(accent == "blue" and p.mauve or p.blue, dark),
        tertiary = readable(p.pink, dark),
        surface = p.base,
        surface_dim = dark and p.mantle or p.surface0,
        shadow = p.crust,
        surface_container_lowest = dark and p.mantle or p.base,
        surface_container_low = p.mantle,
        surface_container = p.mantle,
        -- Light containers darken upward, as Material's do; no light crust is darker than surface0.
        surface_container_high = dark and p.surface0 or p.crust,
        surface_container_highest = dark and p.surface1 or p.surface0,
        on_surface = p.text,
        on_surface_variant = p.subtext0,
        outline = readable(p.overlay0, dark),
        outline_variant = p.surface1,
        red = readable(p.red, dark),
        peach = readable(p.peach, dark),
        yellow = readable(p.yellow, dark),
        green = readable(p.green, dark),
        teal = readable(p.teal, dark),
        blue = readable(p.blue, dark),
    }
end

---The roles of one colour choice: `{ seed, variant, contrast }` from the wallpaper, or `{ preset, accent }`.
---`dark` is apart because T3 Code's file takes both modes.
---@param choice table
---@param dark boolean
---@return table<string, string>
function theme.roles_of(choice, dark)
    return choice.seed and theme.roles(choice.seed, dark, choice.variant, choice.contrast)
        or theme.preset_roles(choice.preset or "catppuccin", dark, choice.accent or "mauve")
end

-- The last choice, with its `dark`, written by `lib/app_colours.lua`, whose write reloads the shell. Missing
-- (first run, `mantle check`) is Catppuccin Mocha.
local found, generated         = pcall(require, "config.wallpaper_colours")
generated                      = found and type(generated) == "table" and generated or {}
local dark                     = generated.dark ~= false
theme.dark                     = dark
-- A malformed seed or variant raises in `palette`; Catppuccin keeps the shell up until the next write.
local valid, roles             = pcall(theme.roles_of, generated, dark)
roles                          = valid and roles or theme.roles_of({}, dark)

-- The swatches everything else derives from.
theme.BG                       = roles.surface
theme.CRUST                    = roles[dark and "shadow" or "surface_container_highest"]
theme.FG                       = roles.on_surface
-- The one secondary-text colour; faded controls use node `opacity`.
theme.DIM                      = roles.on_surface_variant
theme.ACCENT                   = roles.primary
theme.GREEN                    = roles.green
theme.YELLOW                   = roles.yellow
theme.PEACH                    = roles.peach
theme.RED                      = roles.red
theme.BLUE                     = roles.blue
theme.TEAL                     = roles.teal
theme.INACTIVE                 = roles.outline_variant
theme.CLEAR                    = "#00000000"

-- Derived steps from the swatches, so a scheme swap edits only those.
-- Lightening a light ground changes nothing, so light mode steps down Material's containers instead.
theme.ELEVATED                 = dark and lighten(theme.BG, 0.12) or roles.surface_container_high
-- Tertiary text: empty-state hints and graph scales, a step below `DIM`.
theme.TEXT_MUTED               = theme.with_opacity(theme.DIM, theme.opacity.muted)

-- One sheet of glass for the bar, panels, cards and popups; its alpha reaches the compositor, which blurs what is behind.
theme.GLASS                    = theme.with_opacity(theme.BG, theme.opacity.glass)
-- What sits on glass: a control or card, the same under the pointer, a level's track, a field cut into
-- the glass, a hairline, and red for danger. A menu or a tooltip over a panel is opaque.
local control_hover            = theme.mix(theme.INACTIVE, theme.FG, 0.14)
theme.FILL                     = theme.with_opacity(theme.INACTIVE, 0.6)
theme.FILL_HOVER               = theme.with_opacity(control_hover, 0.6)
theme.TRACK                    = theme.with_opacity(control_hover, 0.5)
theme.WELL                     = theme.with_opacity(theme.CRUST, 0.55)
theme.LINE                     = theme.with_opacity(theme.FG, 0.12)
theme.POP                      = roles.surface_container_high
theme.RED_FILL                 = theme.with_opacity(theme.RED, 0.28)
-- A strip of a window a step darker than its glass: a footer, a sidebar.
theme.SHADE                    = theme.with_opacity(theme.CRUST, 0.3)

-- `ACCENT_LIGHT` is the selection plate; `ACCENT_MEDIUM` the open panel's place in the bar,
-- and a lit switch under the pointer.
theme.ACCENT_SUBTLE            = theme.with_opacity(theme.ACCENT, theme.opacity.subtle)
theme.ACCENT_LIGHT             = theme.with_opacity(theme.ACCENT, theme.opacity.light)
theme.ACCENT_MEDIUM            = theme.with_opacity(theme.ACCENT, theme.opacity.medium)
-- Hover for an opaque `ACCENT` ground. The three alpha tints cannot lift an opaque colour, so it
-- is lightened instead.
theme.ACCENT_HOVER             = lighten(theme.ACCENT, 0.16)
theme.GLASS_BORDER             = theme.with_opacity(theme.FG, 0.18)
theme.GLASS_BORDER_HOVER       = theme.with_opacity(theme.FG, 0.34)
-- The inner edge of a bar panel, the launcher and Settings, which keeps them apart from a window of their own colour.
theme.GLASS_EDGE               = theme.with_opacity(dark and "#ffffff" or theme.FG, 0.11)

-- 0.45, not 0.88, because the scrim lies over wallpaper, where 0.88 is a blackout.
theme.SCRIM                    = theme.with_opacity(theme.BG, 0.45)
theme.LAUNCHER_SHADOW          = theme.with_opacity(theme.CRUST, 0.56)

-- Named steps keep `spacing.sm` the same in bar and panel, and let one edit change both.
-- 4, 8, 11, 15 and 22 px on a 1200 px screen, as every size below is chosen for that height.
theme.spacing                  = {
    xs = s(4, 2),
    sm = s(8.4, 4),
    md = s(12, 8),
    lg = s(16, 10),
    xl = s(24, 16),
}

-- Command output, so columns in a log line up.
theme.mono_font                = "JetBrainsMono Nerd Font Mono"
-- Every `config/icons.lua` glyph: one family whose fill axis says on (filled) or off (outline).
theme.symbol_font              = "Material Symbols Rounded"
theme.symbol_axes              = {
    outline = { FILL = 0, wght = 500, opsz = 20 },
    filled = { FILL = 1, wght = 500, opsz = 20 },
}

-- 11, 13, 16, 20, 28 and 44 px: a small label, body, a panel's title, a search field, a hero's name and
-- its big number. Weight is `theme.weight` or regular; `components/cell.lua` sets line height by size.
theme.font                     = {
    xs  = s(12, 10),
    sm  = s(14, 12),
    md  = s(17, 14),
    lg  = s(21, 16),
    xl  = s(30, 20),
    xxl = s(47, 32),
}
theme.weight                   = 600
theme.band_font_size           = s(9, 7)

-- 8 inside a control, 11 for a control or a row, 17 for a sheet of glass.
theme.radius                   = {
    sm = s(8.4, 4),
    md = s(12, 8),
    lg = s(18, 12),
    xl = s(40, 20),
}

-- 16 in a button, 17 in the bar, 20 in a row, 28 over an empty state, 44 in a hero.
theme.icon                     = {
    sm  = s(17, 13),
    md  = s(18, 14),
    lg  = s(21.4, 16),
    xl  = s(30, 22),
    xxl = s(47, 32),
}

-- Keeps adjacent toggles and buttons aligned without pixel literals.
-- 22, 26 for a pill, 32 for a button, 39 for a row or a field, 48 for a row with two lines.
theme.control                  = {
    xs = s(24, 20),
    sm = s(28, 24),
    md = s(34, 28),
    lg = s(42, 34),
}
-- Around a control.
theme.control.xl               = match(theme.control.md, 51, 42)
-- A hero's name and one line, beside its button.
theme.hero_height              = match(theme.control.md, 55, 38)
-- The On/Off pill.
theme.control_width_lg         = s(47, 40)

-- A tile, and the pair a panel leads with.
theme.tile_height              = s(77, 60)
theme.tile_tall                = s(118, 90)
-- The note beside a title that has no cover.
theme.media_note_size          = s(60, 46)
theme.media_cover_size         = s(172, 136)
theme.media_panel_width        = s(514, 420)

theme.border_width             = 1
-- Twice the hairline, for cards floating over wallpaper.
theme.border_width_medium      = 2

-- `control` sizes panel contents; `item` sizes bar controls.
-- `title_width` caps a content-sized caption (about 47 or 74 characters), so the centre zone stays
-- content-sized and its midpoint is the bar's.
theme.title_width              = theme.font.sm * ((MAIN_WIDTH / math.max(1, MAIN_HEIGHT)) > 2.1 and 41 or 26)

-- The wave visualizer's colours, left to right.
theme.SPECTRUM                 = { theme.BLUE, theme.TEAL, theme.GREEN, theme.YELLOW, theme.PEACH }

-- 33 for a bar capsule, 27 by 25 for a button in one, 29 for a workspace's circle and 4 between two, 21 for the title's icon.
theme.item_height              = in_bar(34, 20)
theme.item_radius              = s(18, 6)
theme.bar_button_width         = s(29, 18)
theme.bar_button_height        = in_bar(26, 16)
theme.workspace_size           = in_bar(30, 18)
theme.workspace_pitch          = theme.workspace_size + theme.spacing.xs
theme.bar_title_icon           = in_bar(21.4, 16)
-- Drag-preview shadows keep their output-pixel sizes.
theme.workspace_drag_shadow    = "#000000aa"
theme.workspace_drag_icon_blur = 8
theme.workspace_drag_text_blur = 6
theme.workspace_drag_shadow_y  = 2
-- Holds "Muted" and "150%", so a changing volume moves nothing beside it.
theme.volume_value_width       = s(42, 36)
-- Backdrop blur sigmas: a glass card, a dimmed full-screen wallpaper, the niri overview.
theme.blur                     = { card = 16, wallpaper = 24, overview = 32 }
-- Milliseconds for a node's `animate` table; the engine eases `in_out_quad` by default.
theme.animation_ms             = 147
theme.animation_fast_ms        = 100
-- A pulse rather than a transition, slow enough to read as breathing.
theme.animation_slow_ms        = 250
theme.animation_very_slow_ms   = 400
-- What each move means, as whole `animate` entries.
local SETTLE                   = { 0.2, 0.8, 0.2, 1 }
theme.motion                   = {
    open = { duration = 233, easing = SETTLE },
    close = { duration = theme.animation_ms, easing = { 0.42, 0, 1, 1 } },
    -- A panel changing size or place, and a fold.
    resize = { duration = 200, easing = SETTLE },
    -- The selection plate going to the next choice.
    plate = { duration = 150, easing = SETTLE },
    -- A ground or ink under the pointer.
    hover = 120,
    tooltip_open = 120,
    tooltip_close = 80,
}
-- Notification travel: a card crosses its own width, so twice the base, with the tail of an
-- `out_quint` settle. Derived so it follows the base rather than pinning 294.
theme.notification_slide_ms    = theme.animation_ms * 2
-- For a fill scrubbed by key repeat. An eased tween restarts from a standstill on every retarget and
-- falls behind, and a spring carries its velocity across. 400/42 is critically
-- damped, and a single press still lands in about a tenth of a second.
theme.spring_tracking          = { spring = { stiffness = 400, damping = 42 } }
-- A wheel notch glides to its stop; touchpads still move the offset at once.
theme.scroll_ease              = { duration = theme.animation_fast_ms, easing = "out_cubic" }
-- Bar panels share one card in `modules/shell/panel_host.lua`. A list scrolls past `panel_list_height`,
-- cut between rows by `util.fit_height`, so it needs each row's height: a header or an item's `height`, else `control.lg`.
theme.panel_width              = s(380, 300)
-- Six rows and 28 px of the next, which says there is more.
theme.list_peek                = s(30, 24)
theme.panel_list_height        = theme.control.lg * 6 + theme.list_peek
-- A drag track, so a list of them can be cut between rows.
theme.slider_height            = s(16, 12)
theme.meter_height             = s(6, 4)
theme.section_header_height    = theme.line_height(theme.font.xs) + theme.spacing.xs
-- Where a closed panel sits before `geometry` has measured it; after that it uses `-height`.
theme.panel_slide              = s(760, 570)
-- The clock panel: 430 px, its three buttons at the top, and one 324 px room every view fills.
theme.notification_panel_width = s(461, 380)
theme.clock_tab_height         = s(107, 88)
-- Its narrow side, and a reading's name.
theme.clock_side_width         = s(200, 164)
theme.clock_name_width         = s(86, 72)
theme.clock_view_height        = s(347, 272)
-- The messages take up to this once there are many: the first whole, six more and part of the next.
theme.clock_feed_height        = s(470, 368)
-- The curve, a day's button and the wider column of "Today".
theme.weather_curve_height     = s(90, 70)
theme.weather_day_height       = s(99, 78)
theme.weather_today_width      = s(56, 46)
-- A graph's card at its least, then a row's name, what is left and its percentage.
theme.system_graph_height      = s(90, 72)
theme.system_name_width        = s(75, 60)
theme.system_left_width        = s(105, 84)
theme.system_percent_width     = s(40, 32)

-- As wide as its longest entry, between these.
theme.tray_menu_min_width      = s(150, 120)
theme.tray_menu_width          = s(250, 200)
-- A guard against runaway menus, not a list budget: an ordinary menu never scrolls its Quit away.
theme.tray_menu_height         = s(560, 420)
-- The launcher and Settings share one place on screen: this far under the bar, this tall.
theme.window_top               = s(118, 60)
theme.window_height            = math.min(s(651, 480),
    MAIN_HEIGHT - theme.bar_height - theme.window_top - theme.spacing.lg)
theme.settings_sidebar_width   = s(223, 170)
theme.settings_nav_height      = s(60, 46)
-- Between two settings that share a line.
theme.settings_gap             = s(47, 32)
-- The battery panel's "60% | 80% | Full".
theme.battery_limit_width      = s(193, 150)
-- `components/menu.lua` under a button narrower than this: a player's name, its state and the check.
theme.menu_width               = s(260, 200)
-- Fixed, so versions align down the table.
theme.update_version_width     = s(72, 57)
-- The last nine lines of a run.
theme.update_log_height        = s(188, 146)
theme.update_log_line          = s(18, 14)
theme.recording_thumb          = { width = s(69, 54), height = s(43, 34) }
-- A traceback's paths wrap; its log scrolls rather than filling the screen.
theme.rescue_modal_width       = s(720, 560)
theme.rescue_log_height        = s(320, 240)
-- `components/panel_empty_state.lua`'s height with a glyph, so an empty list reads as a state
-- rather than a gap.
theme.panel_empty_height       = s(118, 90)
theme.notification_width       = s(380, 300)
-- A message's sender icon and its picture.
theme.notification_app_icon    = s(26, 20)
theme.notification_picture     = s(39, 30)
-- The level popup: fixed, so a held volume key moves nothing but the fill, with room for "Muted".
theme.osd_width                = s(283, 220)
theme.osd_height               = match(theme.control.sm, 51, 40)
theme.osd_value_width          = s(47, 38)
-- The polkit and lock cards, narrower than the launcher because each holds a line or two and one field.
theme.dialog_width             = s(450, 360)
-- A dialog that is not a modal sits this far below the top edge, clear of the bar.
theme.dialog_top_margin        = s(96, 64)
-- One calendar day cell, square.
theme.calendar_day             = s(30, 24)

-- The lock screen's clock, set on the wallpaper as the one large thing on it.
theme.lock_clock               = s(160, 96)

-- The launcher's and Settings' window: one size and place, so going between them moves nothing.
theme.modal_width              = match(MAIN_WIDTH, 921, 700)
theme.modal_header             = match(theme.control.md, 61, 48)
theme.modal_footer             = match(theme.control.md, 47, 38)
-- The best match of a search.
theme.top_result_height        = match(theme.control.md, 81, 64)

theme.launcher_icon            = match(theme.top_result_height, 51, 38)
-- A button with a picture over its words, where it shares no row by halves or thirds.
theme.tile_width               = s(120, 84)
-- One window in the workspace preview card.
theme.window_tile_width        = s(240, 180)
theme.preview_tile_width       = s(163, 130)

return theme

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
-- Alone, the swatch reads light-purple `ON_HOVER` at 45% as bright, yet it reaches the screen dark.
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
}

-- Both role sources end the same way: the hover tint is the accent at a middle tone.
local function with_hover(roles, dark)
    local primary = palette.hct(roles.primary)
    roles.on_hover = palette.from_hct { hue = primary.hue, chroma = primary.chroma, tone = dark and 60 or 50 }
    return roles
end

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
    return with_hover(roles, dark)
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
    return with_hover({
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
    }, dark)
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
theme.ON_HOVER                 = roles.on_hover
theme.CLEAR                    = "#00000000"

-- Derived steps from the swatches, so a scheme swap edits only those.
-- Lightening a light ground changes nothing, so light mode steps down Material's containers instead.
theme.ELEVATED                 = dark and lighten(theme.BG, 0.12) or roles.surface_container_high
-- Tertiary text: empty-state hints and graph scales, a step below `DIM`.
theme.TEXT_MUTED               = theme.with_opacity(theme.DIM, theme.opacity.muted)

-- One sheet of glass for the bar, panels, cards and popups; its alpha reaches the compositor, which blurs what is behind.
theme.GLASS                    = theme.with_opacity(theme.BG, 0.81)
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

-- `ACCENT_LIGHT` is the selection plate; `ACCENT_MEDIUM` the open panel's place in the bar.
theme.ACCENT_SUBTLE            = theme.with_opacity(theme.ACCENT, theme.opacity.subtle)
theme.ACCENT_LIGHT             = theme.with_opacity(theme.ACCENT, theme.opacity.light)
theme.ACCENT_MEDIUM            = theme.with_opacity(theme.ACCENT, theme.opacity.medium)
-- Hover for an opaque `ACCENT` ground. The three alpha tints cannot lift an opaque colour, so it
-- is lightened instead.
theme.ACCENT_HOVER             = lighten(theme.ACCENT, 0.16)
theme.GLASS_BORDER             = theme.with_opacity(theme.FG, 0.18)
theme.GLASS_BORDER_HOVER       = theme.with_opacity(theme.FG, 0.34)

-- 0.45, not 0.88, because the scrim lies over wallpaper, where 0.88 is a blackout.
theme.SCRIM                    = theme.with_opacity(theme.BG, 0.45)
theme.LAUNCHER_FILL            = theme.with_opacity(theme.ELEVATED, 0.60)
theme.LAUNCHER_RESULTS         = theme.with_opacity(theme.INACTIVE, 0.88)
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
    xl = s(51, 42),
}
-- The On/Off pill.
theme.control_width_lg         = s(47, 40)

-- A tile, and the pair a panel leads with.
theme.tile_height              = s(77, 60)
theme.tile_tall                = s(118, 90)

theme.border_width             = 1
-- Twice the hairline, for cards floating over wallpaper.
theme.border_width_medium      = 2

-- Surface geometry, shared so a module and its opener cannot disagree.
theme.bar_height               = s(42, 28)

-- `control` sizes panel contents; `item` sizes bar controls.
-- `title_width` caps a content-sized caption (about 47 or 74 characters), so the centre zone stays
-- content-sized and its midpoint is the bar's.
theme.title_width              = theme.font.sm * ((MAIN_WIDTH / math.max(1, MAIN_HEIGHT)) > 2.1 and 41 or 26)

-- The wave visualizer's colours, left to right.
theme.SPECTRUM                 = { theme.BLUE, theme.TEAL, theme.GREEN, theme.YELLOW, theme.PEACH }

-- A third of the screen while media is up, so the spectrum has a span to fill.
theme.center_zone_width        = math.floor(MAIN_WIDTH / 3)

theme.item_height              = s(34, 20)
theme.item_width               = s(34, 20)
theme.item_radius              = s(18, 6)
-- Drag-preview shadows keep their output-pixel sizes.
theme.workspace_drag_shadow    = "#000000aa"
theme.workspace_drag_icon_blur = 8
theme.workspace_drag_text_blur = 6
theme.workspace_drag_shadow_y  = 2
-- The hovered volume control holds "150%" plus a drag track.
theme.volume_expanded_width    = s(220, 140)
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
-- How far a selected item's picture grows, shared by the launcher and wallpaper picker.
theme.selected_scale           = 1.1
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
-- The audio panel's device sliders, taller so the label inside stays readable.
theme.audio_slider_height      = s(20, 16)
theme.meter_height             = s(6, 4)
theme.section_header_height    = s(20, 16)
-- Where a closed panel sits before `geometry` has measured it; after that it uses `-height`.
theme.panel_slide              = s(760, 570)
-- History holds the popup's cards plus the weather and sysinfo widgets.
theme.notification_panel_width = s(460, 380)
theme.notification_list_height = s(640, 480)
-- The clock panel's forecast columns: a weekday, then a degree either side of its range bar.
theme.weather_day_width        = s(44, 36)
theme.weather_degree_width     = s(28, 24)
-- The clock panel's System section: a row's name and value columns, its graphs and the tiles' meters.
theme.system_label_width       = s(64, 52)
theme.system_value_width       = s(58, 48)
theme.system_graph_height      = s(28, 24)
theme.system_spark_height      = s(16, 14)

-- Two named sliders and a mixer.
theme.audio_panel_width        = s(380, 300)

-- An application's own words need more room than the shell's. The 340px card elides
-- "Preferences and settings".
theme.tray_menu_width          = s(300, 240)
-- A guard against runaway menus, not a list budget: an ordinary menu never scrolls its Quit away.
theme.tray_menu_height         = s(560, 420)
theme.idle_modal_width         = s(820, 640)
-- Leave room for the masthead, card padding and an outer margin below the bar.
theme.idle_body_height         = math.min(s(480, 360), MAIN_HEIGHT - theme.bar_height - theme.control.lg
    - theme.spacing.lg * 4 - theme.spacing.md)
-- Duration bars and the AC/battery picker.
theme.idle_bar_width           = s(440, 340)
theme.idle_picker_width        = s(220, 170)
theme.idle_row_height          = s(60, 46)
theme.update_list_height       = s(360, 260)
-- Fixed, so versions align down the table; wide enough for `6.1.0.r4.gc8f50c4-1`.
theme.update_version_width     = s(116, 88)
-- Package name plus installed and available versions.
theme.update_panel_width       = s(520, 400)
-- Keep the log shorter than the package list; its last dozen lines explain a failure.
theme.update_log_height        = s(200, 150)
-- A traceback's paths wrap; its log scrolls rather than filling the screen.
theme.rescue_modal_width       = s(720, 560)
theme.rescue_log_height        = s(320, 240)
-- `components/panel_empty_state.lua`'s height with a glyph, so an empty list reads as a state
-- rather than a gap.
theme.panel_empty_height       = s(118, 90)
theme.notification_width       = s(380, 300)
-- A notification card's sender icon and thumbnail.
theme.notification_app_icon    = s(40, 32)
-- Fixed, because a glyph, a bar and a percentage never change length, and a card resizing under a
-- held volume key would be the only thing moving on screen.
theme.osd_width                = s(300, 240)
-- The toggle layout has no bar and holds whatever the system said, so it is content-sized; this
-- floor keeps "num lock on" from drawing a card as narrow as the words.
theme.osd_toggle_min           = s(220, 176)
theme.osd_height               = s(80, 60)
theme.osd_tile                 = s(48, 36)
theme.osd_track                = s(12, 8)
-- Fits "100%" beside the bar, so the bar never jumps as the number changes length.
theme.osd_value_width          = s(52, 40)
-- A short settle, not a swoop: the card acknowledges a key already pressed, dozens of times a day.
theme.osd_slide                = s(12, 8)
theme.osd_bottom_margin        = s(132, 90)
-- The polkit and lock cards, narrower than the launcher because each holds a line or two and one field.
theme.dialog_width             = s(450, 360)
-- A dialog that is not a modal sits this far below the top edge, clear of the bar.
theme.dialog_top_margin        = s(96, 64)
-- One calendar day cell, square.
theme.calendar_day             = s(30, 24)

-- The lock screen's clock, set on the wallpaper as the one large thing on it.
theme.lock_clock               = s(160, 96)

-- Wider than the shared card, because the artwork sits beside the title and transport rows.
theme.media_panel_width        = s(460, 380)
theme.media_artwork            = s(96, 80)

-- The launcher's window, and the place it shares with Settings.
theme.modal_width              = s(733, 520)
theme.modal_height             = s(651, 460)
theme.modal_top                = s(118, 60)
theme.modal_header             = s(61, 48)
theme.modal_footer             = s(47, 38)
-- The best match of a search.
theme.top_result_height        = s(81, 64)

theme.launcher_width           = s(760, 480)
theme.launcher_top_margin      = s(205, 125)
-- The search pill's height and each rail button's diameter.
theme.launcher_search_height   = s(64, 48)
theme.launcher_mode_gap        = s(10, 8)
theme.launcher_radius          = s(28, 20)
theme.launcher_tile_width      = s(120, 84)
theme.launcher_tile_height     = s(106, 84)
theme.launcher_icon            = s(51, 38)
-- One window in the workspace preview card.
theme.window_tile_width        = s(240, 180)
theme.launcher_tooltip_width   = s(110, 90)
theme.launcher_shadow_blur     = s(24, 16)
theme.launcher_shadow_y        = s(7, 5)

-- The wallpaper picker is a fixed-width card of four columns, which size the tiles.
theme.wallpaper_picker_width   = s(1180, 900)
theme.wallpaper_picker_height  = s(880, 660)
theme.wallpaper_sidebar_width  = s(250, 200)
theme.wallpaper_columns        = 4

return theme

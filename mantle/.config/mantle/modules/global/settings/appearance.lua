-- Colours, the bar's music picture and how the wallpaper is shown. Which picture it is belongs to the launcher.
local theme = require("config.theme")
local icons = require("config.icons")
local presets = require("config.colour_presets")
local util = require("lib.util")
local store = require("lib.store")
local ui_state = require("lib.ui_state")
local settings = require("lib.settings")
local wallpaper = require("lib.wallpaper")
local colour_choice = require("lib.colour_choice")
local cell = require("components.cell")
local action_button = require("components.action_button")
local reveal = require("components.reveal")
local segmented = require("components.segmented")
local parts = require("modules.global.settings.parts")

local PAGE = "appearance"
local function line(...) return parts.line(PAGE, ...) end

local SOURCES = { "wallpaper", "catppuccin", "rosepine", "gruvbox", "tokyonight", "dracula" }
local COLUMNS = 3
local GAP = theme.spacing.sm
local TILE_HEIGHT = theme.settings_nav_height - theme.spacing.xs
local CONTENT = theme.modal_width - theme.settings_sidebar_width - 2 * theme.spacing.xl
local TILE_WIDTH = (CONTENT - (COLUMNS - 1) * GAP) / COLUMNS

local function label_of(source)
    return presets[source] and presets[source].label or "Wallpaper"
end

-- ## Colours
local DOT = theme.spacing.lg
local SAMPLES = 3
local function dots(colours)
    return row {
        align_v = "center",
        -- A picture of one colour leaves its name in line with the others.
        width = SAMPLES * (DOT - theme.spacing.xs),
        children = util.map(colours, function(colour)
            return rect { width = DOT, height = DOT, radius = DOT / 2, margin = { right = -theme.spacing.xs }, background = colour }
        end),
    }
end

-- Three colours of a source: the wallpaper's seeds, or a preset's accent and two that differ from it.
local function sample(source, seeds, scheme)
    if source == "wallpaper" then
        return { table.unpack(seeds, 1, SAMPLES) }
    end
    local preset = presets[source]
    local flavour = preset[scheme == "light" and "light" or "dark"]
    local colours = { flavour[preset.default_accent] }
    for _, name in ipairs({ "blue", "green", "pink", "red" }) do
        if #colours < SAMPLES and not util.find(colours, function(colour) return colour == flavour[name] end) then
            colours[#colours + 1] = flavour[name]
        end
    end
    return colours
end

local function change_wallpaper() ui_state.open_launcher("wallpaper_picker") end
settings.add(PAGE, "Change wallpaper", "wallpaper, background, picture",
    { run = change_wallpaper, does = "Opens your pictures" })

local function source_tile(source)
    local hovered = hover("settings-colours-" .. source)
    local chosen = util.is(store.colour_source, source)
    local name = source == "wallpaper" and "Colours from the wallpaper" or label_of(source)
    settings.add(PAGE, name, "theme, palette, preset")
    return parts.lit(name, row {
        width = TILE_WIDTH,
        height = TILE_HEIGHT,
        padding = { left = theme.spacing.lg, right = theme.spacing.lg },
        spacing = theme.spacing.lg,
        radius = theme.radius.md,
        align_v = "center",
        hover = hovered,
        -- The plate behind is the chosen one's ground.
        background = computed({ chosen, hovered }, function(on, hot)
            return on and theme.CLEAR or hot and theme.FILL_HOVER or theme.FILL
        end),
        accessible_name = label_of(source),
        on_click = util.on_left(function() store:set("colour_source", source) end),
        children = {
            rect {
                align_v = "center",
                children = computed({ colour_choice.from_wallpaper, store.colour_scheme }, function(seeds, scheme)
                    return { dots(sample(source, seeds, scheme)) }
                end),
            },
            cell(label_of(source), util.choose(chosen, theme.ACCENT, theme.FG), theme.font.sm, { bold = chosen, width = "fill", align_v = "center" }),
        },
    })
end

local place = store.colour_source:map(function(source)
    for index, name in ipairs(SOURCES) do
        if name == source then return index - 1 end
    end
    return 0
end)

local source_tiles = rect {
    width = "fill",
    margin = { bottom = theme.spacing.md },
    children = {
        rect {
            width = TILE_WIDTH,
            height = TILE_HEIGHT,
            radius = theme.radius.md,
            background = theme.ACCENT_LIGHT,
            translate = place:map(function(at)
                return { x = at % COLUMNS * (TILE_WIDTH + GAP), y = at // COLUMNS * (TILE_HEIGHT + GAP) }
            end),
            animate = { translate = theme.motion.plate },
        },
        column { width = "fill", spacing = GAP, children = util.map(util.chunk(SOURCES, COLUMNS), function(names)
            return row { width = "fill", spacing = GAP, children = util.map(names, source_tile) }
        end) },
    },
}

local swatches = row {
    margin = { right = -theme.spacing.xs },
    children = colour_choice.candidates:map(function(colours)
        return util.map(colours, function(colour)
            local chosen, hovered = util.is(colour_choice.seed, colour), hover("settings-accent-" .. colour)
            return rect {
                id = colour,
                -- Up to its neighbours and over the whole line.
                height = theme.control.lg,
                padding = { left = theme.spacing.xs, right = theme.spacing.xs },
                hover = hovered,
                accessible_name = "Accent " .. colour,
                on_click = util.on_left(function() colour_choice.set_accent(colour) end),
                children = { rect {
                    width = theme.control.xs,
                    height = theme.control.xs,
                    align_v = "center",
                    radius = theme.control.xs / 2,
                    background = colour,
                    ring = computed({ chosen, hovered }, function(on, hot)
                        return {
                            width = on and theme.border_width_medium or hot and theme.border_width or 0,
                            offset = theme.border_width_medium,
                            color = colour,
                        }
                    end),
                } },
            }
        end)
    end),
}

local from_wallpaper = util.is(store.colour_source, "wallpaper")
local function needs_wallpaper()
    return not from_wallpaper:get() and "Needs Wallpaper colours" or nil
end

-- A switch bound to one stored key.
local function stored(key, options, labels, width)
    return segmented {
        slot = "settings-" .. key,
        options = options,
        labels = labels,
        value = store[key],
        on_select = function(value) store:set(key, value) end,
        width = width or parts.CONTROL,
    }
end

-- ## Wallpaper
local function screen_words(value)
    return value == wallpaper.ALL and "All screens" or settings.screen_name(value)
end
local several = mantle.screens:map(function(screens) return #screens > 1 end)
-- "" where the targeted screens differ.
local fit = wallpaper.current_fit

local HOME = os.getenv("HOME") or ""
local folder_line = wallpaper.folder:map(function(folder)
    local path = wallpaper.FOLDER
    if HOME ~= "" and path:sub(1, #HOME) == HOME then path = "~" .. path:sub(#HOME + 1) end
    if folder.error then return path .. ", " .. folder.error:gsub(" %(os error.*", ""):lower() end
    return folder.ready and
        string.format("%s, %d %s", path, #folder.entries, #folder.entries == 1 and "picture" or "pictures") or path
end)

local headline = store.colour_source:map(function(source)
    return source == "wallpaper" and "Wallpaper colours" or label_of(source)
end)

local node = parts.page(PAGE, {
    title = headline,
    detail = computed({ store.colour_scheme, wallpaper.first }, function(scheme, first)
        return (scheme == "light" and "Light" or "Dark") .. (first.path and ", " .. first.path:match("[^/]+$") or "")
    end),
    action = parts.lit("Change wallpaper", action_button("Change wallpaper", change_wallpaper,
        "settings-change-wallpaper", { glyph = icons.wallpaper })),
}, {
    parts.section("Colours", { first = true }),
    source_tiles,
    line("Accent", swatches, { words = "accent colour, theme accent" }),
    -- The two that only the wallpaper's colours have fold out under it.
    reveal(
        line("Dark or light", stored("colour_scheme", { "dark", "light" }, { dark = "Dark", light = "Light" }),
            { words = "dark mode, light mode, theme mode" }),
        parts.pair(
            line("Style", stored("colour_style", { "tonal_spot", "content", "vibrant" },
                    { tonal_spot = "Calm", content = "Match", vibrant = "Vivid" }, theme.settings_sidebar_width),
                { words = "calm, match, vivid", needs = needs_wallpaper, inline = from_wallpaper }),
            line("Contrast", stored("colour_contrast", { 0, 0.5, 1 }, { [0] = "Normal", [0.5] = "Medium", [1] = "High" },
                    theme.settings_sidebar_width),
                { words = "high contrast", needs = needs_wallpaper, inline = from_wallpaper })),
        from_wallpaper, { slot = "settings-wallpaper-colours", spacing = 0 }),
    line("Music in the bar", stored("media_visualizer", { "wave", "bars" }, { wave = "Wave", bars = "Bars" }),
        { words = "visualizer, music animation, wave" }),
    line("Clock", segmented {
        slot = "settings-clock",
        options = { false, true },
        labels = { [false] = "12-hour", [true] = "24-hour" },
        value = store.clock_24h,
        on_select = function(full)
            store:set("clock_24h", full)
            -- Files and the GTK file windows read this one.
            process.detach("gsettings", { "set", "org.gnome.desktop.interface", "clock-format", full and "24h" or "12h" })
        end,
        width = parts.CONTROL,
    }, { words = "time format, 24 hour, 12 hour, am pm, military time" }),
    parts.section("Wallpaper"),
    line("Show on", parts.choice("settings-show-on", wallpaper.monitor:map(screen_words), function()
        return {
            options = util.concat({ wallpaper.ALL }, wallpaper.outputs()),
            format = screen_words,
            value = wallpaper.monitor:get(),
            on_select = wallpaper.set_monitor,
        }
    end), {
        words = "wallpaper, monitor, display",
        visible = several,
        needs = function() return not several:get() and "Needs a second screen" or nil end,
    }),
    line("Picture fit", segmented {
        slot = "settings-fit",
        options = wallpaper.FITS,
        labels = { cover = "Fill", contain = "Fit", stretch = "Stretch" },
        value = fit,
        on_select = function(value) wallpaper.set_fit(wallpaper.targets(), value) end,
        width = parts.CONTROL,
    }, {
        words = "wallpaper, fill, stretch",
        note = fit:map(function(value) return value == "" and "differs by screen" or "" end),
    }),
    line("Transition effect", parts.choice("settings-transition", wallpaper.effect:map(util.humanize), function()
        return {
            options = wallpaper.effects:get(),
            format = util.humanize,
            value = wallpaper.effect:get(),
            on_select = function(name) store:set("wallpaper_transition", name) end,
        }
    end), { words = "change effect, wallpaper animation" }),
    line("Wallpaper folder", action_button("Open", function()
        ui_state.close_modal(settings.KIND)
        process.detach("xdg-open", { wallpaper.FOLDER })
    end, "settings-wallpaper-folder"), { sub = folder_line, words = "background, pictures" }),
})

return { node = node, live = headline }

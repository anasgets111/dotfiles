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
local segmented = require("components.segmented")
local parts = require("modules.global.settings.parts")

local PAGE = "appearance"
local function line(...) return parts.line(PAGE, ...) end

local SOURCES = { "wallpaper", "catppuccin", "rosepine", "gruvbox", "tokyonight", "dracula" }
local COLUMNS = 3
local GAP = theme.spacing.sm
local TILE_HEIGHT = theme.settings_nav_height - theme.spacing.xs
local CONTENT = theme.settings_width - theme.settings_sidebar_width - 2 * theme.spacing.xl
local TILE_WIDTH = (CONTENT - (COLUMNS - 1) * GAP) / COLUMNS

local function label_of(source)
    return presets[source] and presets[source].label or "Wallpaper"
end

-- ## Colours
local function dots(colours)
    local size = theme.spacing.lg
    return row {
        align_v = "center",
        children = util.map(colours, function(colour)
            return rect { width = size, height = size, radius = size / 2, margin = { right = -theme.spacing.xs }, background = colour }
        end),
    }
end

-- Three colours of a source: the wallpaper's seeds, or a preset's accent and two that differ from it.
local function sample(source, seeds, scheme)
    if source == "wallpaper" then
        return { table.unpack(seeds, 1, 3) }
    end
    local preset = presets[source]
    local flavour = preset[scheme == "light" and "light" or "dark"]
    local colours = { flavour[preset.default_accent] }
    for _, name in ipairs({ "blue", "green", "pink", "red" }) do
        if #colours < 3 and not util.find(colours, function(colour) return colour == flavour[name] end) then
            colours[#colours + 1] = flavour[name]
        end
    end
    return colours
end

local function source_tile(source)
    local hovered = hover("settings-colours-" .. source)
    local chosen = util.is(store.colour_source, source)
    settings.add(PAGE, label_of(source) .. (source == "wallpaper" and " colours" or ""), "theme, palette, preset")
    return parts.lit(label_of(source) .. (source == "wallpaper" and " colours" or ""), row {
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
    spacing = theme.spacing.sm,
    padding = theme.spacing.xs,
    children = colour_choice.candidates:map(function(colours)
        return util.map(colours, function(colour)
            local chosen = util.is(colour_choice.seed, colour)
            return rect {
                id = colour,
                width = theme.control.xs,
                height = theme.control.xs,
                radius = theme.control.xs / 2,
                background = colour,
                ring = chosen:map(function(on)
                    return {
                        width = on and theme.border_width_medium or 0,
                        offset = theme.border_width_medium,
                        color = colour,
                    }
                end),
                accessible_name = "Accent " .. colour,
                on_click = util.on_left(function() colour_choice.set_accent(colour) end),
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
-- Connector or "all". The wallpaper tiles share this name, so a picture goes where this says.
local ALL = "all"
local monitor = state("wallpaper_monitor", ALL)
-- An unplugged pick reads as every screen but is kept for when it returns.
local target = computed({ monitor, mantle.screens }, function(chosen, screens)
    return util.find(screens, function(screen) return screen.name == chosen end) and chosen or ALL
end)

local function targets()
    local chosen = target:get()
    return chosen == ALL and wallpaper.outputs() or { chosen }
end

local function screen_words(value)
    return value == ALL and "All screens" or settings.screen_name(value)
end

-- "" where the targeted screens differ.
local fit = computed({ store.wallpapers, mantle.screens, target }, function(wallpapers, screens, chosen)
    local found
    for _, screen in ipairs(screens) do
        if chosen == ALL or chosen == screen.name then
            local value = wallpaper.fit_in(wallpapers, screen.name)
            if found and found ~= value then return "" end
            found = value
        end
    end
    return found or ""
end)

local HOME = os.getenv("HOME") or ""
local folder_line = wallpaper.folder:map(function(folder)
    local path = wallpaper.FOLDER
    if HOME ~= "" and path:sub(1, #HOME) == HOME then path = "~" .. path:sub(#HOME + 1) end
    if folder.error then return path .. ", " .. folder.error end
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
    action = action_button("Change wallpaper", function() ui_state.active_modal:set("wallpaper_picker") end,
        "settings-change-wallpaper", { glyph = icons.wallpaper }),
}, {
    parts.section("Colours", { first = true }),
    source_tiles,
    line("Accent", swatches, { words = "accent colour, theme accent" }),
    line("Dark or light", stored("colour_scheme", { "dark", "light" }, { dark = "Dark", light = "Light" }),
        { words = "dark mode, light mode, theme mode" }),
    parts.pair(
        line("Style", stored("colour_style", { "tonal_spot", "content", "vibrant" },
                { tonal_spot = "Calm", content = "Match", vibrant = "Vivid" }, theme.settings_sidebar_width),
            { words = "calm, match, vivid", needs = needs_wallpaper }),
        line("Contrast", stored("colour_contrast", { 0, 0.5, 1 }, { [0] = "Standard", [0.5] = "Medium", [1] = "High" },
            theme.settings_sidebar_width), { words = "high contrast", needs = needs_wallpaper }),
        from_wallpaper),
    line("Music in the bar", stored("media_visualizer", { "wave", "bars" }, { wave = "Wave", bars = "Bars" }),
        { words = "visualizer, music animation, wave" }),
    parts.section("Wallpaper"),
    line("Picture fit", segmented {
        slot = "settings-fit",
        options = wallpaper.FITS,
        labels = { cover = "Fill", contain = "Fit", stretch = "Stretch" },
        value = fit,
        on_select = function(value) wallpaper.set_fit(targets(), value) end,
        width = parts.CONTROL,
    }, {
        words = "wallpaper, fill, stretch",
        note = fit:map(function(value) return value == "" and "differs by screen" or "" end),
    }),
    parts.pair(
        line("Transition", parts.choice("settings-transition", wallpaper.effect:map(util.humanize), function()
            return {
                options = wallpaper.effects:get(),
                format = util.humanize,
                value = wallpaper.effect:get(),
                on_select = function(name) store:set("wallpaper_transition", name) end,
            }
        end), { words = "wallpaper animation" }),
        line("Show on", parts.choice("settings-show-on", target:map(screen_words), function()
            return {
                options = util.concat({ ALL }, wallpaper.outputs()),
                format = screen_words,
                value = target:get(),
                on_select = function(value) monitor:set(value) end,
            }
        end), { words = "wallpaper, monitor, display" })),
    line("Folder", action_button("Open", function()
        ui_state.close_modal(settings.KIND)
        process.detach("xdg-open", { wallpaper.FOLDER })
    end, "settings-wallpaper-folder"), { sub = folder_line, words = "wallpaper folder, background, pictures" }),
})

return { node = node, live = headline }

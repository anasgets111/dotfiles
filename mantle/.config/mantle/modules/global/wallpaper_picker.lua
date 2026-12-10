-- A searchable file grid with settings beside it; a click or Enter applies to the chosen screen or
-- to all of them.
--
-- `mantle.folders` follows the folder, so the grid is a `computed` and scans nothing. Tiles decode
-- `async`, which downsizes 4K files off-thread instead of holding the shell for a second on open.
-- There is no wrapping layout, so `rows` chunks into `theme.wallpaper_columns`.
local theme = require("config.theme")
local icons = require("config.icons")
local cell = require("components.cell")
local glyph = require("components.glyph")
local search_bar = require("components.search_bar")
local ui_state = require("lib.ui_state")
local modal = require("components.modal")
local wallpaper = require("lib.wallpaper")
local util = require("lib.util")
local panel_card = require("components.panel_card")
local panel_empty_state = require("components.panel_empty_state")
local segmented = require("components.segmented")
local section_header = require("components.section_header")
local spinner = require("components.spinner")
local store = require("lib.store")
local app_colours = require("lib.app_colours")
local presets = require("config.colour_presets")

local KIND = "wallpaper_picker"
local SCROLL = scroll("wallpaper_grid")
local COLUMNS = theme.wallpaper_columns
-- `"all"` is the "All displays" option; no connector has that name.
local ALL = "all"
local STEPS = {
    ISO_Left_Tab = -1,
    Tab = 1,
    Left = -1,
    Right = 1,
    Up = -COLUMNS,
    Down = COLUMNS,
    Page_Up = -COLUMNS * 3,
    Page_Down = COLUMNS * 3,
}

local query = state("wallpaper_query", "")
local selected_path = state("wallpaper_selected", "")
local monitor = state("wallpaper_monitor", ALL)

-- Fit whole tiles and gaps inside the grid card's inner width.
local card_padding = theme.spacing.lg
local grid_padding = theme.spacing.sm
local tile_gap = theme.spacing.xs
local grid_inner = theme.wallpaper_picker_width
    - 2 * card_padding
    - theme.wallpaper_sidebar_width
    - theme.spacing.md
    - 2 * grid_padding
local TILE_WIDTH = math.floor((grid_inner - (COLUMNS - 1) * tile_gap) / COLUMNS)
local TILE_HEIGHT = math.floor(TILE_WIDTH * 9 / 16)
-- The grid shows whole rows, and the card shrinks to fit them, so `reveal`'s least move lands on a
-- row edge instead of cutting the top row.
local rows_budget = theme.wallpaper_picker_height - 2 * card_padding - theme.control.xl - theme.spacing.md
    - 2 * grid_padding
local VISIBLE_ROWS = math.floor((rows_budget + tile_gap) / (TILE_HEIGHT + tile_gap))
local GRID_HEIGHT = VISIBLE_ROWS * (TILE_HEIGHT + tile_gap) - tile_gap

local trimmed = query:map(function(text)
    return util.trim(text):lower()
end)

-- Names lowercased once per folder change, not per keystroke.
local folder_entries = mantle.folders:map(function(files)
    local folder = wallpaper.folder_in(files)
    local entries = folder and folder.entries or {}
    local lowered = {}
    for i, entry in ipairs(entries) do
        lowered[i] = entry.name:lower()
    end
    return { entries = entries, lowered = lowered }
end, { entries = {}, lowered = {} })

---@return FileEntry[]
local filtered = computed({ folder_entries, trimmed }, function(folder, needle)
    if needle == "" then
        return folder.entries
    end
    local found = {}
    for i, name in ipairs(folder.lowered) do
        if name:find(needle, 1, true) then
            found[#found + 1] = folder.entries[i]
        end
    end
    return found
end, {})

local rows = filtered:map(function(entries)
    return util.chunk(entries, COLUMNS)
end)

-- An unplugged selection reads as "all" but is kept, so a replugged screen gets it back.
local effective_monitor = computed({ monitor, mantle.screens }, function(chosen, screens)
    return util.find(screens, function(screen) return screen.name == chosen end) and chosen or ALL
end, ALL)

local function targets_now()
    local chosen = effective_monitor:get()
    return chosen == ALL and wallpaper.outputs() or { chosen }
end

-- `read`'s answer for the targeted screens, or `""` where they disagree, so the badge and the ring
-- never pick between conflicting answers.
local function targeted(read)
    return computed({ store.wallpapers, mantle.screens, effective_monitor },
        function(wallpapers, screens, chosen)
            local first
            for _, screen in ipairs(screens) do
                if chosen == ALL or chosen == screen.name then
                    local value = read(wallpapers, screen.name)
                    if first ~= nil and value ~= first then
                        return ""
                    end
                    first = value
                end
            end
            return first or ""
        end, "")
end

local current_path = targeted(wallpaper.path_in)
local current_fit = targeted(wallpaper.fit_in)

local function index_of(entries, path)
    for index, entry in ipairs(entries) do
        if entry.path == path then
            return index
        end
    end
    return 0
end

-- `selected_path` if visible, else the applied file, else the first tile.
local effective_selected = computed({ selected_path, current_path, filtered }, function(chosen, applied, entries)
    return util.find({ chosen, applied }, function(path) return index_of(entries, path) > 0 end)
        or (entries[1] and entries[1].path) or ""
end)

local function move(delta)
    local entries = filtered:get()
    if #entries == 0 then
        return
    end
    local current = math.max(1, index_of(entries, effective_selected:get()))
    local next_index = math.max(1, math.min(current + delta, #entries))
    selected_path:set(entries[next_index].path)
    SCROLL:reveal(math.ceil(next_index / COLUMNS))
end

-- With no query, ring `applied` (default the applied file) and scroll to it; else the first match.
local function reset_selection(applied)
    local entries = filtered:get()
    local index = math.max(1, trimmed:get() == "" and index_of(entries, applied or current_path:get()) or 1)
    selected_path:set(entries[index] and entries[index].path or "")
    SCROLL:reveal(math.ceil(index / COLUMNS))
end

local function close()
    ui_state.close_modal(KIND)
end

local function apply(path)
    if path == nil or path == "" then
        return
    end
    wallpaper.set(targets_now(), path)
end

-- A pointer resting where the picker opens enters a tile without moving; that tile takes the
-- selection on the next motion, so the ring opens on the applied wallpaper.
local moving, resting = false, nil
ui_state.modal_pointer:map(function(at)
    return at
end):on_change(function(at, before)
    if at == nil then
        moving, resting = false, nil
    elseif before == nil then
        moving = false
    elseif at.x ~= before.x or at.y ~= before.y then
        moving = true
        if resting then
            selected_path:set(resting)
        end
        resting = nil
    end
end)
ui_state.on_modal_close(KIND, function()
    selected_path:set("")
end)

---@param entry FileEntry
local function tile(entry)
    local hovered = hover("wallpaper-tile-" .. entry.path)
    local selected = effective_selected:map(function(path)
        return path == entry.path
    end)
    local applied = current_path:map(function(path)
        return path == entry.path
    end)
    return rect {
        width = TILE_WIDTH,
        height = TILE_HEIGHT,
        radius = theme.radius.lg,
        clip = "rounded",
        hover = hovered,
        background = theme.GLASS_CONTENT,
        border_width = util.choose(selected, theme.border_width_medium, theme.border_width),
        border_color = computed({ selected, hovered }, function(on, hot)
            if on then
                return theme.ACCENT
            end
            return hot and theme.GLASS_BORDER_HOVER or theme.GLASS_BORDER
        end),
        on_hover = function(inside)
            if inside and moving then
                selected_path:set(entry.path)
            end
            resting = inside and not moving and entry.path or nil
        end,
        on_click = function(_, mouse_button)
            if mouse_button ~= "left" then
                return
            end
            selected_path:set(entry.path)
            apply(entry.path)
        end,
        children = {
            -- Zooms with the selection, so keys and pointer show the same tile; cut by the rounded box.
            image {
                source = entry.path,
                fit = "cover",
                async = true,
                width = "fill",
                height = "fill",
                scale = util.choose(selected, theme.selected_scale, 1),
                animate = { scale = { duration = theme.animation_fast_ms, easing = "out_cubic" } },
            },
            -- Bottom name strip.
            rect {
                width = "fill",
                height = theme.control.md,
                align_v = "end",
                -- Card glass, not the scrim: xs text over a bright photo needs the near-opaque ground.
                background = theme.GLASS,
                padding = { left = theme.spacing.sm, right = theme.spacing.sm },
                children = {
                    cell(entry.name, theme.FG, theme.font.xs, { width = "fill", align = "center", align_v = "center" }),
                },
            },
            rect {
                width = theme.control.xs,
                height = theme.control.xs,
                radius = theme.control.xs / 2,
                margin = { left = theme.spacing.sm, top = theme.spacing.sm },
                background = theme.ACCENT,
                visible = applied,
                children = {
                    glyph(icons.check, theme.text_contrast(theme.ACCENT), theme.font.xs, { align = "center", align_v = "center" }),
                },
            },
        },
    }
end

local function grid_row(entries)
    local tiles = {}
    for _, entry in ipairs(entries) do
        tiles[#tiles + 1] = tile(entry)
    end
    return row { width = "fill", spacing = tile_gap, children = tiles }
end

local grid = list {
    width = "fill",
    height = GRID_HEIGHT,
    scroll = SCROLL,
    spacing = tile_gap,
    items = rows,
    each = grid_row,
    key = function(entries)
        local paths = {}
        for i, entry in ipairs(entries) do
            paths[i] = entry.path
        end
        return table.concat(paths, "\n")
    end,
}

local folder_state = computed({ mantle.folders, filtered }, function(files, shown)
    local folder = wallpaper.folder_in(files)
    if folder == nil or not folder.ready then
        return "loading"
    elseif folder.error then
        return "error"
    elseif #folder.entries == 0 then
        return "empty"
    elseif #shown == 0 then
        -- Only reachable with a query: an empty needle keeps every entry.
        return "no_match"
    end
    return "ok"
end, "loading")

local function state_is(name)
    return folder_state:map(function(current)
        return current == name
    end)
end

local empty_states = {
    panel_empty_state("Loading wallpapers…", state_is("loading"), { icon = spinner(state_is("loading"), theme.icon.xl) }),
    panel_empty_state(
        mantle.folders:map(function(files)
            local folder = wallpaper.folder_in(files)
            return string.format("Cannot read %s: %s", wallpaper.FOLDER, folder and folder.error or "")
        end, string.format("Cannot read %s: ", wallpaper.FOLDER)),
        state_is("error"),
        { icon = icons.wallpaper }
    ),
    panel_empty_state("No wallpapers found", state_is("empty"), { icon = icons.wallpaper }),
    panel_empty_state("No results found", state_is("no_match")),
}

-- Enter calls `on_submit`, then `on_change("")` as the field clears. `current_path` still holds the
-- old file until the store pushes, so that `on_change` rings the path just submitted.
local submitted
local search_focus = focus_target("wallpaper_search")
local search = search_bar(textfield {
    placeholder = "Search wallpapers…",
    focus_target = search_focus,
    on_change = function(text)
        query:set(text)
        reset_selection(submitted)
        submitted = nil
    end,
    on_submit = function()
        submitted = effective_selected:get()
        apply(submitted)
    end,
    on_cancel = function(cleared)
        if cleared then
            search_focus:request()
        else
            close()
        end
    end,
    on_key = function(key)
        if STEPS[key.name] then
            move(STEPS[key.name])
            return true
        end
    end,
})

-- Each option set is one segmented bar. The monitor bar's options are a signal, since screens change.
local monitor_row = segmented {
    slot = "wallpaper-monitor",
    options = mantle.screens:map(function(screens)
        local options = { ALL }
        for _, screen in ipairs(screens or {}) do
            if screen.name and screen.name ~= "" then
                options[#options + 1] = screen.name
            end
        end
        return options
    end),
    value = effective_monitor,
    format = function(value)
        return value == ALL and "All displays" or value
    end,
    on_select = function(value)
        monitor:set(value)
        reset_selection()
    end,
}

local fit_labels, fit_values = {}, {}
for _, fit in ipairs(wallpaper.FITS) do
    fit_labels[fit.value] = fit.label
    fit_values[#fit_values + 1] = fit.value
end
local fit_row = segmented {
    slot = "wallpaper-fit",
    options = fit_values,
    value = current_fit,
    format = function(value)
        return fit_labels[value]
    end,
    on_select = function(value)
        wallpaper.set_fit(targets_now(), value)
    end,
}

-- Three to a bar, as many bars as the effects need: six names in one 220px bar would not fit.
local EFFECTS_PER_ROW = 3
local effect_rows = wallpaper.effects:map(function(names)
    return util.chunk(names, EFFECTS_PER_ROW)
end)

local effect_grid = list {
    width = "fill",
    direction = "vertical",
    spacing = theme.spacing.xs,
    items = effect_rows,
    each = function(names)
        return segmented {
            slot = "wallpaper-effect-" .. names[1],
            options = names,
            value = wallpaper.effect,
            -- The file's name is the value; its title is what a person reads.
            format = function(name)
                return name:sub(1, 1):upper() .. name:sub(2)
            end,
            on_select = wallpaper.set_effect,
        }
    end,
    key = function(names)
        return table.concat(names, "|")
    end,
}

-- Colours from the wallpaper or a preset scheme; for the wallpaper, how strongly they follow it. Then
-- dark or light, and which accent leads.
local SOURCES = { "wallpaper", "catppuccin", "rosepine", "gruvbox", "tokyonight", "dracula" }
local source_bars = {}
for index, names in ipairs(util.chunk(SOURCES, EFFECTS_PER_ROW)) do
    source_bars[index] = segmented {
        slot = "wallpaper-colour-source-" .. index,
        options = names,
        value = store.colour_source,
        format = function(name) return presets[name] and presets[name].label or "Wallpaper" end,
        on_select = function(name) store:set("colour_source", name) end,
    }
end
local source_grid = column { width = "fill", spacing = theme.spacing.xs, children = source_bars }
local from_wallpaper = store.colour_source:map(function(source) return source == "wallpaper" end)
local STYLES = { tonal_spot = "Calm", content = "Match", vibrant = "Vivid" }
local style_row = segmented {
    visible = from_wallpaper,
    slot = "wallpaper-colour-style",
    options = { "tonal_spot", "content", "vibrant" },
    value = store.colour_style,
    format = function(value) return STYLES[value] end,
    on_select = function(value) store:set("colour_style", value) end,
}
local CONTRASTS = { [0] = "Standard", [0.5] = "Medium", [1] = "High" }
local contrast_row = segmented {
    visible = from_wallpaper,
    slot = "wallpaper-colour-contrast",
    options = { 0, 0.5, 1 },
    value = store.colour_contrast,
    format = function(value) return CONTRASTS[value] end,
    on_select = function(value) store:set("colour_contrast", value) end,
}
local mode_row = segmented {
    slot = "wallpaper-colour-mode",
    options = { "dark", "light" },
    value = store.colour_scheme,
    format = function(value) return value == "dark" and "Dark" or "Light" end,
    on_select = function(value) store:set("colour_scheme", value) end,
}
local accent_row = segmented {
    slot = "wallpaper-colour-accent",
    options = app_colours.candidates,
    value = app_colours.seed,
    swatch = true,
    on_select = app_colours.set_accent,
}

-- Escape and a click outside close the picker, as they do the launcher, so the sidebar has no ×.
local sidebar = column {
    width = theme.wallpaper_sidebar_width,
    align_v = "start",
    spacing = theme.spacing.md,
    children = {
        cell(util.bold("Wallpaper settings"), theme.FG, theme.font.lg, { width = "fill" }),
        section_header("monitor"),
        monitor_row,
        -- Mixed fits across the targeted screens light no tile, so the label says so.
        section_header(current_fit:map(function(fit)
            return fit == "" and "fill mode · mixed" or "fill mode"
        end)),
        fit_row,
        section_header("transition"),
        effect_grid,
        section_header("colours"),
        source_grid,
        style_row,
        contrast_row,
        mode_row,
        accent_row,
        section_header("folder"),
        cell(wallpaper.FOLDER, theme.DIM, theme.font.xs, { width = "fill" }),
        cell(filtered:map(function(entries)
            return #entries == 1 and "1 file" or string.format("%d files", #entries)
        end), theme.DIM, theme.font.xs, { width = "fill" }),
    },
}

local body = row {
    width = "fill",
    height = "fill",
    spacing = theme.spacing.md,
    children = {
        -- A `rect` stacks, so an empty state centres over the grid instead of under its `fill`.
        panel_card({ rect { width = "fill", height = "fill", children = { grid, table.unpack(empty_states) } } }, {
            width = "fill",
            height = "fill",
            outlined = true,
            padding = grid_padding,
        }),
        sidebar,
    },
}

return modal({
    kind = KIND,
    reset_on_close = { SCROLL },
    card = panel_card({ search, body }, {
        width = theme.wallpaper_picker_width,
        height = theme.wallpaper_picker_height - (rows_budget - GRID_HEIGHT),
        spacing = theme.spacing.md,
        padding = card_padding,
        tone = "dialog",
    }),
})

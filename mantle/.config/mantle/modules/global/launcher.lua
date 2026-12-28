-- Autofocus search, Tab for the mode rail, arrows and Enter. A layer surface, not an `xdg_toplevel`,
-- which niri would tile beside other windows.
--
-- `selected_id` holds the last key or hover choice; `effective_selected` keeps it while visible
-- and falls back to the first. Mouse and arrows move the same selection.
--
-- Search mode shows a row of recent apps over every other app while the query is empty, then one
-- row of app tiles, one of open windows, and the first provider to claim the query: currency,
-- calculator, then web.
-- Windows mode shows live pictures of the open windows and focuses one.
-- Apps mode is the whole grid, A-Z until a query ranks it.
-- Ranking, the web provider and the mode rail live in `launcher/`.
local theme = require("config.theme")
local icons = require("config.icons")
local cell = require("components.cell")
local section_header = require("components.section_header")
local glyph = require("components.glyph")
local util = require("lib.util")
local store = require("lib.store")
local ui_state = require("lib.ui_state")
local modal = require("components.modal")
local app_provider = require("modules.global.launcher.apps")
local calc = require("modules.global.launcher.calc")
local currency = require("modules.global.launcher.currency")
local mode_rail = require("modules.global.launcher.rail")
local web_provider = require("modules.global.launcher.web")
local window_tile = require("components.window_tile")

---What a provider returns when it claims a query, and the whole of what the special row draws. One
---table carries these fields because a `computed` can hold it.
---@class LauncherRow
---@field kind "currency"|"calc"|"web" What `activate` does with `payload`: copy it, or open it.
---@field hint string The verb beside the Enter keycap: what Enter does to this row.
---@field icon string
---@field icon_is_text? boolean A flag or a sign for the text fonts, not an icon.
---@field title string The answer itself, or the query a web row searches.
---@field subtitle string
---@field payload string

local KIND = "launcher"
local MODES = {
    { id = "apps",       label = "Apps",       icon = icons.launcher },
    { id = "windows",    label = "Windows",    icon = icons.windows },
    { id = "wallpapers", label = "Wallpapers", icon = icons.wallpaper },
    { id = "calc",       label = "Calculator", icon = icons.calc },
    { id = "web",        label = "Web",        icon = icons.web },
}
local PROMPTS = {
    search = "Search",
    apps = "Search apps",
    windows = "Search windows",
    calc = "Enter an expression",
    web = "Search the web",
}
-- Special-row id in `selected_id`, not a desktop-file id; desktop-file ids never start with a space.
local SPECIAL = " special"

local WEB_MS = 340
local PANEL_MS = 210

local SIZE = theme.launcher_search_height
local SEARCH_PADDING = theme.spacing.xl
local RESULTS_PADDING = theme.spacing.sm
-- Selections nest in the results card's corners.
local SELECTION_RADIUS = theme.launcher_radius - RESULTS_PADDING
local COLUMNS = math.floor((theme.launcher_width - 2 * RESULTS_PADDING) / theme.launcher_tile_width)
local VISIBLE_ROWS = 5
local WINDOW_COLUMNS = 3
local WINDOW_WIDTH = math.floor(COLUMNS * theme.launcher_tile_width / WINDOW_COLUMNS)
local STEPS = { Left = -1, Right = 1, Up = -1, Down = 1, Home = -1, End = 1 }
local SCROLL = scroll("launcher_grid")

local query = state("launcher_query", "")
local selected_id = state("launcher_selected", "")
local mode = state("launcher_mode", "search")
local rail = state("launcher_rail", false)
local rail_focus = state("launcher_rail_focus", 1)
local search_focus = focus_target("launcher_search")
local web = util.is(mode, "web")
local on_rail = mode_rail.binder(rail)

-- The web pill's press: a dip over 25% of the run and a rise over the next 37%, mirrored on exit.
local web_moving = pulse(web, WEB_MS)

-- Durations are whole milliseconds.
local function web_ms(fraction)
    return math.floor(fraction * WEB_MS + 0.5)
end

local function press(rest, pressed, entering)
    return {
        duration = WEB_MS,
        keyframes = {
            rest,
            { value = rest,    duration = entering and 0 or web_ms(0.38) },
            { value = pressed, duration = web_ms(entering and 0.25 or 0.37) },
            { value = rest,    duration = web_ms(entering and 0.37 or 0.25) },
        },
    }
end
local function shadows(blur, y)
    return { { color = theme.LAUNCHER_SHADOW, blur = blur, offset = { x = 0, y = y } } }
end
local SHADOWS = shadows(theme.launcher_shadow_blur, theme.launcher_shadow_y)
local press_runs = {}
for _, entering in ipairs({ true, false }) do
    local lift = theme.launcher_shadow_y * 0.43
    press_runs[entering] = {
        scale = press({ x = 1, y = 1 }, { x = 0.985, y = 0.945 }, entering),
        shadows = press(SHADOWS, shadows(theme.launcher_shadow_blur * 0.72, theme.launcher_shadow_y - lift), entering),
    }
end

-- The pill's reveal runs over 36-80% of the web transition, mirrored on exit.
local pill_motion = web:map(function(on)
    local window = { duration = web_ms(0.44), delay = web_ms(on and 0.36 or 0.2) }
    return { width = window, opacity = window, scale = window }
end)

local EMPTY_MATCHES = { apps = {}, best = 0, used = 0 }
local trimmed = query:map(util.trim)
-- Gate ranking on mode and lowercased trimmed query: calc, web and windows never show apps, and trailing
-- spaces or case changes leave the ranked list intact.
local app_needle = computed({ mode, trimmed }, function(current, text)
    if current == "calc" or current == "web" or current == "windows" then
        return false
    end
    return text:lower()
end)
local app_index = mantle.applications:map(app_provider.index, {})
local matches = computed({ app_index, app_needle, store.app_usage }, function(index, text, usage)
    if text == false then
        return EMPTY_MATCHES
    end
    return app_provider.rank(index, text, usage)
end)
local function by_name(left, right)
    return left.name:lower() < right.name:lower()
end
-- By workspace while the query is empty, else best match first; ties keep the workspace order.
local open_windows = computed({ mode, trimmed, mantle.windows, mantle.applications },
    function(current, text, open, applications)
        if current ~= "windows" and (current ~= "search" or text == "") then return {} end
        if text == "" then return open.windows end
        local needle, scores, found = text:lower(), {}, {}
        for index, window in ipairs(open.windows) do
            local app = util.app_entry(applications, window.app_id)
            local title = window.title:lower()
            -- A long title holds almost any few letters in order, so it needs the query whole.
            local score = math.max(app_provider.score((app and app.name or window.app_id):lower(), needle, 80),
                title:find(needle, 1, true) and app_provider.score(title, needle, 60) or -1)
            if score >= 0 then
                found[#found + 1] = window
                scores[window] = score - index / 1000
            end
        end
        table.sort(found, function(left, right) return scores[left] > scores[right] end)
        return found
    end, {})
-- Tile groups, titled where one search shows two: recent apps over the rest, or apps over open windows.
local sections = computed({ matches, mode, trimmed, open_windows }, function(found, current, text, windows)
    if current == "windows" then
        return { { apps = windows, windows = true } }
    end
    local apps = found.apps
    if text ~= "" then
        if current ~= "search" then
            return { { apps = apps } }
        end
        -- Under the apps, so Enter still launches the best match.
        return {
            { apps = { table.unpack(apps, 1, math.min(#apps, COLUMNS)) } },
            {
                title = #windows > 0 and "Open windows" or nil,
                apps = { table.unpack(windows, 1, math.min(#windows, WINDOW_COLUMNS)) },
                windows = true,
            },
        }
    end
    local recent = current == "search" and math.min(found.used, COLUMNS) or 0
    local rest = { table.unpack(apps, recent + 1) }
    table.sort(rest, by_name)
    if recent == 0 then
        return { { apps = rest } }
    end
    return { { title = "Recent", apps = { table.unpack(apps, 1, recent) } }, { title = "All apps", apps = rest } }
end)
local results = sections:map(function(groups)
    return util.concat(groups[1] and groups[1].apps, groups[2] and groups[2].apps)
end)
-- The grid's items: a title, or one row of tiles.
local rows = sections:map(function(groups)
    local items = {}
    for _, group in ipairs(groups) do
        items[#items + 1] = group.title and { title = group.title } or nil
        for _, chunk in ipairs(util.chunk(group.apps, group.windows and WINDOW_COLUMNS or COLUMNS)) do
            items[#items + 1] = { apps = chunk, windows = group.windows }
        end
    end
    return items
end)

-- The first provider that claims wins; web takes every other query.
local special = computed(
    { trimmed, matches, store.currency_rates, store.currency_updated_at, util.today, mode },
    function(text, found, rates, updated_at, today, current)
        if text == "" or current == "apps" or current == "windows" then
            return nil
        end
        if current == "calc" then
            return calc.claims(text)
        end
        if current == "web" then
            return web_provider.claims(text)
        end
        -- A bare currency code yields to a good app match; a subsequence is weak.
        local weak = found.best < 2000
        return currency.claims(text, rates, updated_at, weak, today) or calc.claims(text) or web_provider.claims(text)
    end
)
-- Web mode draws no panel, as the reference; Enter still opens its row.
local special_shown = computed({ special, web }, function(row, on)
    return row ~= nil and not on
end)

-- `selected_id` when its row shows, else the first. Calculator and currency answers lead; a web
-- fallback trails the apps.
local effective_selected = computed({ selected_id, results, special }, function(id, apps, row)
    if id == SPECIAL and row then
        return id
    end
    if util.find(apps, function(app) return app.id == id end) then
        return id
    end
    if row and (row.kind ~= "web" or #apps == 0) then
        return SPECIAL
    end
    return apps[1] and apps[1].id or ""
end)

-- Left and right stay on their row, up and down keep the column the next row allows, and down from
-- the last row reaches the special row. Home and End jump to the first and last app.
local function move(key)
    local items = rows:get()
    local lines = {}
    for index, item in ipairs(items) do
        lines[#lines + 1] = item.apps and { index = index, apps = item.apps } or nil
    end
    local id = effective_selected:get()
    local line, column = #lines + 1, 1
    for at, entry in ipairs(lines) do
        for position, app in ipairs(entry.apps) do
            if app.id == id then
                line, column = at, position
            end
        end
    end
    if key == "Left" or key == "Right" then
        column = column + STEPS[key]
    elseif key == "Home" or key == "End" then
        line = key == "Home" and 1 or #lines
        column = key == "Home" and 1 or math.huge
    else
        line = line + STEPS[key]
    end
    local entry = lines[line]
    if not entry then
        if key == "Down" and line > #lines and special_shown:get() then
            selected_id:set(SPECIAL)
        end
        return
    end
    local app = entry.apps[(key == "Left" or key == "Right") and column or math.min(column, #entry.apps)]
    if app then
        selected_id:set(app.id)
        -- Up and Home show a row's title with it.
        local titled = (key == "Up" or key == "Home") and items[entry.index - 1] and items[entry.index - 1].title
        SCROLL:reveal(titled and entry.index - 1 or entry.index)
    end
end

-- Every open starts a blank search. On close it would refill the grid while the card fades out.
ui_state.active_modal:on_change(function(kind)
    if kind ~= KIND then
        return
    end
    mode:set("search")
    rail:set(false)
    query:set("")
    selected_id:set("")
    search_focus:set_text("")
end)

local function close()
    ui_state.close_modal(KIND)
end

local function choose_mode(target)
    rail:set(false)
    if target == "wallpapers" then
        return ui_state.active_modal:set("wallpaper_picker")
    end
    mode:set(target)
    selected_id:set("")
    SCROLL:scroll_to(0)
    search_focus:request()
end

local function activate()
    -- The card still takes clicks and Enter while it fades out.
    if ui_state.active_modal:get() ~= KIND then
        return
    end
    local id = effective_selected:get()
    if id == "" then
        return
    end
    if util.find(open_windows:get(), function(window) return window.id == id end) then
        -- Hyprland refuses to focus a window while the launcher holds the keyboard, until it unmaps.
        timer(theme.animation_ms + 50, function() mantle.windows:focus(id) end)
        return close()
    end
    if id == SPECIAL then
        local row = special:get()
        if not row then
            return
        end
        if row.kind == "web" then
            mantle.applications:open_url(row.payload)
        else
            -- A Wayland selection lives as long as its owner, and a `process.run` child is
            -- reaped with its Renderer, taking the clipboard with it.
            process.detach("wl-copy", { "--", row.payload })
        end
    else
        mantle.applications:launch(id)
        -- Counted once the card is gone: a new count reorders the grid under the fade.
        timer(theme.animation_ms + 50, function()
            local usage = store.app_usage:get()
            local count = usage[id] and usage[id].count or 0
            store:set("app_usage", util.with(usage, id, { count = count + 1, last = os.time() }))
        end)
    end
    close()
end

-- Enter and leave count as crossings, so the selection follows a pointer already in place.
local function selectable(id, node)
    node.background = effective_selected:map(function(selected)
        return selected == id and theme.ACCENT_LIGHT or theme.CLEAR
    end)
    node.animate = { background = theme.animation_fast_ms }
    node.on_hover = function(inside)
        if inside then
            selected_id:set(id)
        end
    end
    node.on_click = function(_, mouse_button)
        if mouse_button == "left" then
            selected_id:set(id)
            activate()
        end
    end
    return node
end

---@param app AppSummary
local function app_tile(app)
    return column(selectable(app.id, {
        hover = hover("launcher-app-" .. app.id),
        width = theme.launcher_tile_width,
        height = theme.launcher_tile_height,
        radius = SELECTION_RADIUS,
        -- Top-aligned, so icons line up across one- and two-line names.
        spacing = theme.spacing.xs,
        padding = { top = theme.spacing.md, left = theme.spacing.xs, right = theme.spacing.xs },
        children = {
            icon {
                name = app.icon or "application-x-executable",
                size = theme.launcher_icon,
                align_h = "center",
                scale = effective_selected:map(function(selected)
                    return selected == app.id and theme.selected_scale or 1
                end),
                animate = { scale = { duration = theme.animation_fast_ms, easing = "out_cubic" } },
            },
            -- Two lines, so "LibreOffice Calc" and "LibreOffice Writer" stay apart.
            cell(app.name, theme.FG, theme.font.sm, { width = "fill", align = "center", wrap = "word", max_lines = 2 }),
        },
    }))
end

---@param window WindowEntry
local function open_window_tile(window)
    return window_tile.new(window, selectable(window.id, {
        hover = hover("launcher-window-" .. window.id),
        width = WINDOW_WIDTH,
        radius = SELECTION_RADIUS,
    }))
end

local grid_height = rows:map(function(items)
    return util.fit_height(items, VISIBLE_ROWS * theme.launcher_tile_height, 0, function(item)
        return item.title and theme.section_header_height
            or item.windows and window_tile.height(WINDOW_WIDTH) or theme.launcher_tile_height
    end, function(item) return not item.title end)
end)

local grid = list {
    width = "fill",
    height = grid_height,
    visible = grid_height:map(function(height)
        return height > 0
    end),
    scroll = SCROLL,
    items = rows,
    each = function(item)
        local child
        if item.title then
            child = section_header(item.title)
        else
            local tiles = {}
            for i, app in ipairs(item.apps) do
                tiles[i] = item.windows and open_window_tile(app) or app_tile(app)
            end
            child = row { children = tiles }
        end
        -- Centred as a block, so a short last row stays in its columns.
        return rect {
            width = COLUMNS * theme.launcher_tile_width,
            align_h = "center",
            padding = item.title and { left = theme.spacing.sm } or nil,
            children = { child },
        }
    end,
    -- A desktop-file id never starts with a space, so a title never keys like a row.
    key = function(item)
        if item.title then
            return " " .. item.title
        end
        local ids = {}
        for i, app in ipairs(item.apps) do
            ids[i] = app.id
        end
        return table.concat(ids, "\n")
    end,
}

local function special_field(key)
    return special:map(function(row)
        return row and row[key] or ""
    end)
end

-- Leading glyph, the answer over its source, then what Enter does, shown only while it would.
local special_row = row(selectable(SPECIAL, {
    hover = hover("launcher-special"),
    width = "fill",
    height = theme.control.xl,
    radius = SELECTION_RADIUS,
    visible = special_shown,
    spacing = theme.spacing.sm,
    padding = { left = theme.spacing.sm, right = theme.spacing.sm },
    children = {
        -- One node, the family chosen by signal: a flag or a coin sign needs the text fonts, whose
        -- fallback chain ends in the colour emoji face.
        cell(special_field("icon"), theme.FG, theme.icon.xl, {
            align_v = "center",
            font = special:map(function(row)
                return not (row and row.icon_is_text) and theme.symbol_font or nil
            end),
            font_variations = theme.symbol_axes.outline,
        }),
        column {
            width = "fill",
            align_v = "center",
            children = {
                -- An answer is the news; a web query is only echoed.
                cell(special_field("title"), theme.FG, theme.font.xl, {
                    width = "fill",
                    bold = special:map(function(row)
                        return row ~= nil and row.kind ~= "web"
                    end),
                }),
                cell(special_field("subtitle"), theme.DIM, theme.font.sm, { width = "fill" }),
            },
        },
        row {
            align_v = "center",
            spacing = theme.spacing.sm,
            visible = util.is(effective_selected, SPECIAL),
            children = {
                cell(special_field("hint"), theme.DIM, theme.font.sm, { align_v = "center" }),
                rect {
                    width = theme.control.xs,
                    height = theme.control.xs,
                    radius = theme.radius.sm,
                    border_width = theme.border_width,
                    border_color = theme.GLASS_BORDER_HOVER,
                    children = { glyph(icons.enter, theme.FG, theme.icon.sm, { align = "center", align_v = "center" }) },
                },
            },
        },
    },
}))

local body_height = computed({ grid_height, special_shown }, function(height, has_row)
    if has_row then
        height = height + (height > 0 and theme.spacing.xs or 0) + theme.control.xl
    end
    return height > 0 and height + 2 * RESULTS_PADDING or 0
end)
local expanded = body_height:map(function(height)
    return height > 0
end)
local card_height = body_height:map(function(height)
    return SIZE + (height > 0 and theme.spacing.md + height or 0)
end)

local function tip(label, hovered, x)
    return rect {
        width = theme.launcher_tooltip_width,
        height = theme.control.xs,
        translate = util.lift(x, function(left)
            return { x = left, y = -theme.control.xs - theme.spacing.sm }
        end),
        opacity = util.choose(hovered, 1, 0),
        animate = { opacity = theme.animation_fast_ms },
        radius = theme.radius.md,
        background = theme.ELEVATED,
        children = { cell(label, theme.FG, theme.font.sm, { align = "center", align_v = "center" }) },
    }
end

local engine_label = geometry("launcher_engine_label")
local pill_width = engine_label:map(function(box)
    return box.width + theme.spacing.md + theme.control.sm
end)
local return_hover = hover("launcher-return")
local pill_close_hover = hover("launcher-pill-close")

local mode_hovers = {}
for index in ipairs(MODES) do mode_hovers[index] = hover("launcher-mode-" .. index) end

-- Enter empties the field after `on_submit`; this puts the text back, and the next open blanks it.
local kept
local search = on_rail(row {
    height = SIZE,
    align_v = "center",
    spacing = theme.spacing.sm,
    padding = { left = SEARCH_PADDING, right = SEARCH_PADDING },
    children = {
        rect {
            hover = return_hover,
            width = theme.icon.lg,
            height = theme.icon.lg,
            align_v = "center",
            radius = theme.icon.lg / 2,
            background = util.choose(return_hover, theme.ACCENT_SUBTLE, theme.CLEAR),
            animate = { background = theme.animation_fast_ms },
            on_click = function()
                choose_mode("search")
            end,
            children = { glyph(icons.search, theme.DIM, theme.icon.lg, { align = "center", align_v = "center" }) },
        },
        rect {
            width = computed({ web, pill_width }, function(on, width)
                return on and width or 0
            end),
            height = theme.control.md,
            align_v = "center",
            radius = theme.control.md / 2,
            background = theme.ACCENT_LIGHT,
            clip = "rounded",
            opacity = util.choose(web, 1, 0),
            scale = util.choose(web, 1, 0.92),
            animate = pill_motion,
            children = { row {
                width = "fill",
                height = "fill",
                align_v = "center",
                padding = { left = theme.spacing.md },
                children = {
                    cell(web_provider.ENGINE, theme.FG, theme.font.md, { width = "fill", align_v = "center" }),
                    rect {
                        hover = pill_close_hover,
                        width = theme.control.sm,
                        height = "fill",
                        on_click = function()
                            choose_mode("search")
                        end,
                        children = { glyph(icons.close, theme.DIM, theme.icon.sm, { align = "center", align_v = "center" }) },
                    },
                },
            } },
        },
        textfield {
            id = "launcher_input",
            focus_target = search_focus,
            -- Above the longest link that opens, so a longer one is refused, not cut.
            max_length = 4096,
            width = "fill",
            height = "fill",
            autofocus = true,
            focus_ring = false,
            font_size = theme.font.xl,
            foreground = theme.FG,
            placeholder = computed({ mode, rail, table.unpack(mode_hovers) }, function(current, open, ...)
                for index, entry in ipairs(MODES) do
                    if open and select(index, ...) then return entry.label end
                end
                return PROMPTS[current]
            end),
            on_change = function(text)
                text, kept = kept or text, nil
                -- Enter reports its emptied field after it closed the launcher.
                if ui_state.active_modal:get() ~= KIND then
                    return
                end
                query:set(text)
                selected_id:set("")
                SCROLL:scroll_to(0)
                if text ~= "" then
                    rail:set(false)
                end
            end,
            on_submit = function(text)
                kept = text ~= "" and text or nil
                if rail:get() then
                    choose_mode(MODES[rail_focus:get()].id)
                else
                    activate()
                end
                search_focus:set_text(text)
            end,
            -- Escape closes the rail, leaves a mode, then closes; the engine clears text first and
            -- drops focus on every Escape, so each stage that stays takes it back.
            on_cancel = function(cleared)
                if rail:get() then
                    rail:set(false)
                elseif not cleared and mode:get() ~= "search" then
                    choose_mode("search")
                elseif not cleared then
                    return close()
                end
                search_focus:request()
            end,
            on_key = function(press)
                local key = press.name
                local step = (key == "ISO_Left_Tab" or key == "Left") and -1 or 1
                if rail:get() and (key == "Left" or key == "Right" or key == "Tab" or key == "ISO_Left_Tab") then
                    rail_focus:set((rail_focus:get() - 1 + step) % #MODES + 1)
                elseif key == "Tab" or key == "ISO_Left_Tab" then
                    rail_focus:set(1)
                    for index, entry in ipairs(MODES) do
                        if entry.id == mode:get() then
                            rail_focus:set(index)
                        end
                    end
                    rail:set(true)
                elseif STEPS[key] then
                    move(key)
                else
                    return false
                end
                return true
            end,
        },
    },
}, { width = mode_rail.width })

local search_layers = {
    on_rail(rect { height = "fill", radius = SIZE / 2, compositor_blur = true }, { width = mode_rail.width }),
    shader {
        -- Leave room for the last circle's spring overshoot.
        width = theme.launcher_width + theme.spacing.md,
        height = "fill",
        source = mantle.config_dir .. "/shaders/launcher_sheen.frag",
        params = {
            fill = theme.rgba(theme.LAUNCHER_FILL),
            sheen = theme.rgba(theme.GLASS_BORDER_HOVER),
            shade = theme.rgba(theme.LAUNCHER_SHADOW),
            edge_width = theme.border_width,
            gap = theme.launcher_mode_gap,
            layout_width = theme.launcher_width,
        },
        progress = util.choose(rail, 1, 0),
        shadows = SHADOWS,
        animate = computed({ web_moving, web }, function(moving, on)
            local run = { progress = { duration = mode_rail.MS, easing = "linear" } }
            if moving then
                run.shadows = press_runs[on].shadows
            end
            return run
        end),
    },
    search,
    -- Measures the engine name for the pill, which animates a number, not a content size.
    text { content = web_provider.ENGINE, font_size = theme.font.md, geometry = engine_label, opacity = 0 },
    tip("Search", return_hover, SEARCH_PADDING + (theme.icon.lg - theme.launcher_tooltip_width) / 2),
    tip("Return to search", pill_close_hover, pill_width:map(function(width)
        return SEARCH_PADDING + theme.icon.lg + theme.spacing.sm + width
            - (theme.control.sm + theme.launcher_tooltip_width) / 2
    end)),
}
search_layers = util.concat(search_layers, mode_rail.buttons({
    open = rail,
    focus = rail_focus,
    mode = mode,
    modes = MODES,
    choose = choose_mode,
    bind = on_rail,
}))

return modal({
    kind = KIND,
    reset_on_close = { SCROLL },
    card = column {
        width = theme.launcher_width,
        height = card_height,
        align_h = "center",
        align_v = "start",
        margin = { top = theme.launcher_top_margin },
        spacing = theme.spacing.md,
        children = {
            rect {
                width = "fill",
                height = SIZE,
                animate = computed({ web_moving, web }, function(moving, on)
                    return moving and { scale = press_runs[on].scale } or {}
                end),
                children = search_layers,
            },
            column {
                width = "fill",
                height = body_height,
                visible = util.linger(expanded, PANEL_MS),
                opacity = util.choose(expanded, 1, 0),
                animate = {
                    height = { duration = PANEL_MS, easing = "out_cubic" },
                    opacity = { duration = PANEL_MS, easing = "out_cubic", from = 0 },
                },
                spacing = theme.spacing.xs,
                padding = RESULTS_PADDING,
                background = theme.LAUNCHER_RESULTS,
                compositor_blur = expanded,
                radius = theme.launcher_radius,
                clip = "rounded",
                border_width = theme.border_width,
                border_color = theme.GLASS_BORDER,
                shadows = SHADOWS,
                children = { grid, special_row },
            },
        },
    },
})

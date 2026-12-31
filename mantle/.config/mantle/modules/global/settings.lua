-- The Settings window's content: search and the sections at the left, the chosen page at the right. The modal
-- host owns the glass; `lib/settings.lua` where the window is.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local ui_state = require("lib.ui_state")
local settings = require("lib.settings")
local cell = require("components.cell")
local glyph = require("components.glyph")
local input = require("components.input")
local fade = require("components.fade")
local action_button = require("components.action_button")
local panel_row = require("components.panel_row")
local panel_empty_state = require("components.panel_empty_state")
local menu = require("modules.global.settings.menu")
local parts = require("modules.global.settings.parts")
local question = require("modules.global.screen_question")

local KIND = settings.KIND
local PAGES = {
    appearance = require("modules.global.settings.appearance"),
    screens = require("modules.global.settings.screens"),
    sleep = require("modules.global.settings.sleep"),
    updates = require("modules.global.settings.updates"),
    recording = require("modules.global.settings.recording"),
    phone = require("modules.global.settings.phone"),
}

local query = state("settings_query", "")
local picked = state("settings_result", 1)
local results_scroll = scroll("settings_results")
local results = query:map(function(text)
    local found, words = settings.find(text), util.trim(text)
    if #found == 0 and words ~= "" then
        found[1] = {
            name = string.format('Search the Launcher for "%s"', words),
            icon = icons.launcher,
            does = "Apps, windows, actions and the web",
            run = function() ui_state.open_launcher("launcher", words) end,
            nothing = true,
        }
    end
    return found
end)
local searching = query:map(function(text) return util.trim(text) ~= "" end)

ui_state.on_modal_close(KIND, function() menu.close() end)

-- What Escape closes before the window.
local function step_back()
    if not menu.close() and not question.go_back() then
        ui_state.close_modal(KIND)
    end
end

local search_focus = focus_target("settings_search")
local function clear_search()
    search_focus:set_text("")
    query:set("")
end
local function top_of(id) scroll("settings_" .. id):scroll_to(0) end

-- Every open starts at the top with no search. On close it would show while the card fades out.
ui_state.active_modal:on_change(function(kind)
    if kind == KIND then
        clear_search()
        top_of(settings.page:get())
    end
end)
settings.page:on_change(function(id)
    menu.close()
    top_of(id)
end)
-- A link from elsewhere shows its page over a search.
settings.hit:on_change(clear_search)
local ARROWS = { Up = -1, Down = 1 }

local function on_key(key)
    if key.name == "Escape" then
        return menu.close() or question.go_back()
    elseif menu.key(key.name) then
        return true
    end
    local step = ARROWS[key.name]
    if step == nil then
        return false
    elseif searching:get() then
        picked:set(math.max(1, math.min(#results:get(), picked:get() + step)))
        results_scroll:reveal(picked:get())
    else
        local at = settings.PAGES[settings.page:get()].index + step
        settings.page:set(settings.PAGES[math.max(1, math.min(#settings.PAGES, at))].id)
    end
    return true
end

local search = input {
    slot = "settings-search",
    field = textfield {
        padding = { left = theme.spacing.sm, right = theme.spacing.md },
        placeholder = "Search settings",
        accessible_name = "Search settings",
        autofocus = true,
        focus_target = search_focus,
        on_change = function(text)
            -- Enter reports its emptied field after it left the window, which still shows while it fades out.
            if ui_state.active_modal:get() ~= KIND then return end
            picked:set(1)
            query:set(text)
        end,
        on_submit = function()
            local entry = results:get()[picked:get()]
            if not menu.key("Return") and entry then settings.go(entry) end
        end,
        on_cancel = function(cleared)
            search_focus:request()
            if not cleared then step_back() end
        end,
        on_key = on_key,
    },
}
search.children = { row {
    width = "fill",
    height = "fill",
    align_v = "center",
    padding = { left = theme.spacing.md },
    children = { glyph(icons.search, theme.FG, theme.icon.md, { align_v = "center" }), search.children[1] },
} }

local PITCH = theme.settings_nav_height + theme.spacing.xs

local function section(page)
    local slot = "settings-nav-" .. page.id
    local hovered = hover(slot)
    local chosen = computed({ settings.page, searching }, function(current, on) return current == page.id and not on end)
    local ink = util.choose(chosen, theme.ACCENT, theme.FG)
    return rect {
        width = "fill",
        -- Clickable up to the next one.
        height = PITCH,
        padding = { bottom = theme.spacing.xs },
        hover = hovered,
        accessible_name = page.name,
        on_click = util.on_left(function()
            clear_search()
            settings.page:set(page.id)
        end),
        children = { row {
            width = "fill",
            height = theme.settings_nav_height,
            padding = { left = theme.spacing.md, right = theme.spacing.md },
            spacing = theme.spacing.md,
            radius = theme.radius.md,
            align_v = "center",
            background = computed({ hovered, chosen }, function(hot, on)
                return hot and not on and theme.FILL or
                    theme.CLEAR
            end),
            animate = { background = theme.motion.hover },
            children = {
                glyph(page.icon, ink, theme.icon.lg, { align_v = "center" }),
                column { width = "fill", align_v = "center", children = {
                    cell(page.name, ink, theme.font.sm, { bold = true, width = "fill" }),
                    cell(PAGES[page.id].live, theme.DIM, theme.font.xs, { width = "fill" }),
                } },
            },
        } },
    }
end

local sidebar = column {
    width = theme.settings_sidebar_width,
    height = "fill",
    padding = theme.spacing.md,
    background = theme.SHADE,
    children = {
        search,
        -- Scrolls on a screen too short for every page.
        column {
            width = "fill",
            height = "fill",
            margin = { top = theme.spacing.lg, bottom = theme.spacing.sm },
            scroll = scroll("settings_nav"),
            children = { rect { width = "fill", children = {
                rect {
                    width = "fill",
                    height = theme.settings_nav_height,
                    radius = theme.radius.md,
                    background = theme.ACCENT_LIGHT,
                    opacity = util.choose(searching, 0, 1),
                    translate = settings.page:map(function(id) return { x = 0, y = (settings.PAGES[id].index - 1) * PITCH } end),
                    animate = { translate = theme.motion.plate },
                },
                column { width = "fill", children = util.map(settings.PAGES, section) },
            } } },
        },
        action_button("Launcher", function() ui_state.open_launcher("launcher") end, "settings-launcher",
            { glyph = icons.launcher, width = "fill" }),
    },
}

local function kind_of(entry)
    return entry.needs and entry.needs() or entry.does
        or not entry.row and "Settings page" or settings.PAGES[entry.page].name
end

local RESULTS_TOP = theme.spacing.xl - theme.spacing.md
local BEST_HEIGHT = theme.window_top - theme.spacing.xl - theme.spacing.md

local function result(item)
    local entry, slot = item.entry, "settings-result-" .. item.index
    local chosen = util.is(picked, item.index)
    local function follow() settings.go(entry) end
    if item.index > 1 then
        local line = panel_row {
            slot = slot, icon = entry.icon, title = entry.name, note = kind_of(entry), on_activate = follow,
            top = item.index == 2 and theme.spacing.sm or nil,
        }
        line.background = computed({ chosen, hover(slot) }, function(on, hot)
            return on and theme.ACCENT_LIGHT or hot and theme.FILL or theme.CLEAR
        end)
        return line
    end
    local control = parts.control_of(entry)
    return row {
        width = "fill",
        height = BEST_HEIGHT,
        margin = { left = -theme.spacing.md, right = -theme.spacing.md },
        padding = { left = theme.spacing.md, right = theme.spacing.md },
        spacing = theme.spacing.lg,
        radius = theme.radius.md,
        align_v = "center",
        background = util.choose(chosen, theme.ACCENT_LIGHT, theme.CLEAR),
        -- With a name it holds the keyboard after a click on its control, so Enter still follows it.
        accessible_name = entry.name,
        on_click = util.on_left(follow),
        on_key = function(key)
            if key.name == "Return" then follow() end
            return key.name == "Return"
        end,
        children = {
            glyph(entry.icon, theme.FG, theme.icon.xxl, { align_v = "center" }),
            column { width = "fill", align_v = "center", children = {
                cell(entry.name, theme.FG, theme.font.xl, { bold = true, width = "fill" }),
                cell(kind_of(entry), theme.DIM, theme.font.sm, { width = "fill" }),
            } },
            -- A near miss of the control does not leave the search.
            control and rect {
                align_v = "center",
                visible = control.shown,
                -- A grey control is lost on the plate without a dark ground; an accent one is lost with it.
                radius = control.node.radius,
                background = util.lift(control.node.background or theme.CLEAR, function(ground)
                    return (ground == theme.FILL or ground == theme.FILL_HOVER) and theme.WELL or theme.CLEAR
                end),
                animate = { background = theme.motion.hover },
                cursor = "default",
                on_click = function() util.clicked() end,
                children = { control.node },
            } or nil,
        },
    }
end

local results_list = fade(list {
    width = "fill",
    max_height = theme.window_height - 2 * RESULTS_TOP,
    scroll = results_scroll,
    animate = { scroll = theme.scroll_ease },
    items = results:map(function(found)
        local items = {}
        for index, entry in ipairs(found) do items[index] = { index = index, entry = entry } end
        return items
    end),
    key = function(item) return item.index .. item.entry.name .. (item.entry.page or "") end,
    each = result,
}, {
    name = "settings_results",
    content = results:map(function(found)
        return BEST_HEIGHT + (#found > 1 and theme.spacing.sm or 0) + (#found - 1) * theme.control.lg
    end)
})

local results_view = column {
    id = "results",
    width = "fill",
    height = "fill",
    -- The best result's plate reaches past the text, so it stands as far from the top as from the sides.
    padding = { left = theme.spacing.xl, right = theme.spacing.xl, top = RESULTS_TOP, bottom = RESULTS_TOP },
    children = {
        panel_empty_state("No setting has that name",
            results:map(function(found) return found[1] ~= nil and found[1].nothing == true end), { icon = icons.search }),
        results_list,
    },
}

local views = { results = results_view }
for id, page in pairs(PAGES) do
    views[id] = rect { id = id, width = "fill", height = "fill", children = { page.node } }
end
for _, view in pairs(views) do parts.view(view) end

local content = rect {
    width = "fill",
    height = "fill",
    clip = "box",
    children = computed({ settings.page, searching }, function(id, on) return { views[on and "results" or id] } end),
}

return {
    kind = KIND,
    height = theme.window_height,
    -- The desktop is what the page changes.
    clear = util.is(settings.page, "appearance"),
    focus = search_focus,
    back = menu.close,
    body = { rect {
        width = "fill",
        height = "fill",
        geometry = menu.window,
        on_key = on_key,
        children = {
            row { width = "fill", height = "fill", children = { sidebar, content } },
            menu.node(),
        },
    } },
}

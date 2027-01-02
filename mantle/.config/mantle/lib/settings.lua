-- Where the Settings window is, and every setting's name for search. Its pages add their own rows here as they
-- are built, so a row and its search entry never disagree.
local util = require("lib.util")
local icons = require("config.icons")
local ui_state = require("lib.ui_state")
local actions = require("lib.actions")
local asusd = require("lib.asusd")

local M = {}

M.KIND = "settings"
-- `words` are other names of a page. `holds` are things on it, which the launcher finds the page by and the search of
-- Settings finds the rows by.
M.PAGES = {
    {
        id = "appearance",
        name = "Appearance",
        icon = icons.wallpaper,
        words = "theme settings, look, style",
        holds =
        "colours, theme, clock, time format, dark mode, light mode, accent, contrast, transition, picture fit, catppuccin, gruvbox, tokyo night, dracula",
    },
    {
        id = "screens",
        name = "Screens",
        icon = icons.display,
        words = "display, monitor, second screen, external screen",
        holds = "resolution, refresh rate, scale",
    },
    {
        id = "sleep",
        name = "Sleep and power",
        icon = icons.awake,
        words = "power, idle, lock, sleep, timeout, screen timeout, timer, sleep timer",
    },
    {
        id = "updates",
        name = "Updates",
        icon = icons.updates,
        words = "update, upgrade, packages",
        holds = "aur, developer tools",
    },
    {
        id = "recording",
        name = "Recording",
        icon = icons.record_dot,
        words = "record, capture, video",
        holds = "quality, frame rate",
    },
    { id = "phone", name = "Phone", icon = icons.phone_link, words = "kde connect, android" },
}
for index, page in ipairs(M.PAGES) do
    M.PAGES[page.id], page.index = page, index
end

M.page = state("settings_page", "appearance")
-- The open tab of a page that has tabs, by page.
M.tabs = state("settings_tabs", {})
-- The row a search or a link led to, lit once; `count` tells a second visit from the first.
M.hit = state("settings_hit", { name = "", count = 0 })

-- What the battery's panel holds here: without a battery, the power mode and what a mouse or headset has left. ""
-- where the bar has no button for it.
M.battery_name = computed({ mantle.battery, mantle.power, asusd.state }, function(battery, power, asus)
    if battery.present then return "Battery" end
    local modes = asus and asus.profiles or power.profiles or {}
    return #battery.peripherals == 0 and "" or #modes > 0 and "Power mode and devices" or "Devices"
end, "Battery")

-- What search looks through, beside the panels in `lib/actions.lua`: `{ page, name, words, tab?, needs?, run?, does? }`.
-- A page's own entry has no `row`.
M.entries = {}
for _, page in ipairs(M.PAGES) do
    M.entries[#M.entries + 1] = { page = page.id, name = page.name, icon = page.icon, words = page.words }
end

--- `needs` says what must change before the row shows. `run` is what a result does in place of opening the page, once
--- nothing is needed, and `does` says so.
---@param page string
---@param name string
---@param words? string
---@param opts? { tab?: string, does?: string, run?: fun(), needs?: fun(): string? }
function M.add(page, name, words, opts)
    opts = opts or {}
    M.entries[#M.entries + 1] = {
        page = page,
        name = name,
        words = words,
        tab = opts.tab,
        needs = opts.needs,
        run = opts.run,
        does = opts.does,
        row = true,
        icon = M.PAGES[page].icon,
    }
end

--- Opens a page, its tab and the row called `name`, which lights up.
---@param page string
---@param name? string
---@param tab? string
function M.open(page, name, tab)
    if M.PAGES[page] == nil then
        return
    end
    M.page:set(page)
    M.tabs:set({ [page] = tab })
    M.hit:set({ name = name or "", count = M.hit:get().count + 1 })
    ui_state.active_modal:set(M.KIND)
    -- From the launcher, whose field has the keyboard. A click elsewhere asks nothing: the search takes it itself.
    focus_target("settings_search"):request()
end

---@param page string
function M.toggle(page)
    if ui_state.active_modal:get() == M.KIND and M.page:get() == page then
        ui_state.close_modal(M.KIND)
    else
        M.open(page)
    end
end

--- Whether the window is open on `page`, for the bar button that leads there.
---@param page string
function M.showing(page)
    return computed({ ui_state.active_modal, M.page }, function(kind, current)
        return kind == M.KIND and current == page
    end)
end

for index, page in ipairs(M.PAGES) do
    actions.add {
        id = "settings-" .. page.id,
        name = page.name,
        icon = page.icon,
        words = page.words .. (page.holds and ", " .. page.holds or ""),
        group = "Settings",
        at = index,
        kind = "page",
        verb = "Open " .. page.name .. " settings",
        -- What was typed may name one setting of the page, which then lights up.
        run = function(query)
            local entry = util.find(M.find(query), function(found) return found.page == page.id end)
            M.open(page.id, entry and entry.row and entry.name or nil, entry and entry.tab)
        end,
    }
end

-- `mantle call settings.toggle sleep`
action("settings.toggle", M.toggle)

--- What a person calls a screen, by its connector: "Laptop screen", its model, or the connector.
---@param connector string
---@param description? string
function M.screen_name(connector, description)
    if connector:find("^eDP") or connector:find("^LVDS") or connector:find("^DSI") then
        return "Laptop screen"
    end
    local screen = util.find(mantle.screens:get(), function(item) return item.name == connector end)
    return screen and screen.model ~= "" and screen.model or description ~= "" and description or connector
end

-- Mantle's words about a screen change, for a person.
---@param text string
function M.screen_problem(text)
    if text:find("is the last lit screen", 1, true) then
        return "This is the only screen that is on, so it stays on."
    elseif text:find("has no mode", 1, true) then
        return "This screen cannot show that size."
    elseif text:find("have not changed yet", 1, true) then
        return "The screen is still changing. Try again in a moment."
    elseif text:find(": asked for", 1, true) then
        return "The screen did not take the change, so it went back."
    end
    return util.sentence(text)
end

-- How well `entry` answers `query`, or 0: its whole name, the start of it, a word people also use, the start of
-- any word, then every typed word somewhere.
local function fold(text)
    return (text:lower():gsub("color", "colour"):gsub("é", "e"):gsub("’", "'"))
end
local function score(entry, query)
    local name, words = fold(entry.name), fold(entry.words or "")
    local bonus = entry.page and not entry.row and 0.5 or 0
    if name == query then return 9 + bonus end
    if name:sub(1, #query) == query then return 7 + bonus end
    local all = " " .. name .. ", " .. words .. ","
    if (", " .. words .. ","):find(", " .. query .. ",", 1, true) then return 7 end
    if all:find("[ ]" .. query:gsub("%p", "%%%0") .. "[ ,]") then return 6 + bonus end
    if (" " .. name):find(" " .. query, 1, true) then return 5 + bonus end
    for part in query:gmatch("%S+") do
        if not all:find(" " .. part, 1, true) then return 0 end
    end
    return query:find(" ", 1, true) and 4 or 2
end

---@param text string
---@return table[] Best first, one that cannot be used now after those that can.
function M.find(text)
    local query = fold(util.trim(text))
    if query == "" then
        return {}
    end
    local found = {}
    local panels = util.map(util.filter(actions.list, function(action)
        return action.kind == "panel" and (action.visible == nil or action.visible:get() == true)
    end), function(panel)
        return {
            name = panel.name,
            icon = panel.icon,
            words = panel.words,
            does = "Opens its panel",
            run = function() panel.run(text) end,
        }
    end)
    for index, entry in ipairs(util.concat(panels, M.entries)) do
        -- Between equals, a page goes first, then a panel, then a row.
        local rank = entry.row and 3 or entry.page and 1 or 2
        local points = score(entry, query)
        if entry.needs and entry.needs() then points = points / 10 end
        if points > 0 then
            found[#found + 1] = { entry = entry, points = points, index = rank * 1000 + index }
        end
    end
    table.sort(found, function(left, right)
        if left.points ~= right.points then return left.points > right.points end
        return left.index < right.index
    end)
    return util.map(found, function(item) return item.entry end)
end

--- Follows one of `find`'s entries.
function M.go(entry)
    if entry.run and not (entry.needs and entry.needs()) then
        entry.run()
    else
        M.open(entry.page, entry.row and entry.name or nil, entry.tab)
    end
end

return M

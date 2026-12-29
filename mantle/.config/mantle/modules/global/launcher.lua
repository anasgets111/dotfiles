-- One search over five tabs: Everything, Apps, Windows, Actions and Wallpapers, in the window
-- `modules/global/modal_host.lua` draws.
--
-- Each tab is a sheet from `launcher/layout.lua`, drawn by `launcher/draw.lua`; the plate, the arrow keys and the
-- scrolling read its places. `selected_id` holds the last key or click; `selected` keeps it while it shows and
-- falls back to the first. Actions come from `lib/actions.lua`, sums, currency and the web from `launcher/`.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local store = require("lib.store")
local ui_state = require("lib.ui_state")
local actions = require("lib.actions")
local power = require("lib.power")
local settings = require("lib.settings")
local wallpaper = require("lib.wallpaper")
local notification_state = require("lib.notification_state")
local cell = require("components.cell")
local chip = require("components.chip")
local fade = require("components.fade")
local glyph = require("components.glyph")
local spinner = require("components.spinner")
local segmented = require("components.segmented")
local window_tile = require("components.window_tile")
local section_header = require("components.section_header")
local action_button = require("components.action_button")
local panel_empty_state = require("components.panel_empty_state")
local apps = require("modules.global.launcher.apps")
local calc = require("modules.global.launcher.calc")
local currency = require("modules.global.launcher.currency")
local draw = require("modules.global.launcher.draw")
local layout = require("modules.global.launcher.layout")
local search = require("modules.global.launcher.search")
local web = require("modules.global.launcher.web")

---What `calc`, `currency` and `web` answer a query with.
---@class Answer
---@field name string
---@field note string
---@field icon? string
---@field mark? string A flag or a sign for the text fonts, in place of `icon`.
---@field payload? string What Enter copies.
---@field url? string What Enter opens.
---@field verb? string
---@field address? boolean A web address, which leads the results.
---@field more? Answer[]

local KIND = "launcher"
-- The Wallpapers tab has its own `modal` value, so its key opens and closes just that.
local WALLPAPERS = "wallpaper_picker"
local OURS = { [KIND] = true, [WALLPAPERS] = true }

local TABS = { "everything", "apps", "windows", "actions", "wallpapers" }
local HINTS = {
    everything = "Search or type a sum",
    apps = "Search apps",
    windows = "Search windows",
    actions = "Search actions",
    wallpapers = "Search wallpapers",
}

local COUNTDOWN = 10
-- A double click must not start a countdown and confirm it.
local ARM_GUARD = 0.6
-- Hyprland refuses to focus a window while the launcher holds the keyboard, and a screenshot must not show it.
local GONE_MS = theme.motion.close.duration + 50
local MESSAGE_MS = 8000
-- A pointer on its way elsewhere tries no wallpaper.
local REST_MS = 120
local SETTLE_MS = 120

local tab = state("launcher_tab", "everything")
local home = state("launcher_home", "everything")
local query = state("launcher_query", "")
local selected_id = state("launcher_selected", "")
local armed = state("launcher_armed", "")
local asking = state("launcher_asking", false)
local deadline = state("launcher_deadline", 0)
local message = state("launcher_message", "")
-- What the message offers to bring back: `{ wallpapers }` as they were, or `{ notifications = true }`.
local undo = state("launcher_undo", {})
-- The app whose own actions show, and the one keys point at.
local menu_id = state("launcher_menu", "")
local menu_at = state("launcher_menu_at", 1)
local search_focus = focus_target("launcher_search")
local SCROLL = scroll("launcher_results")
-- A new list starts where it belongs; only moves within it are eased.
local starts = state("launcher_starts", 0)
local JUMP_MS = 100

local trimmed = query:map(util.trim)
local typed = trimmed:map(function(text) return text ~= "" end)
local previewing = util.is(ui_state.active_modal, WALLPAPERS)
local showing = ui_state.active_modal:map(function(kind) return OURS[kind] == true end)

-- What there is to find.
local app_index = mantle.applications:map(apps.index, {})
local recent_apps = computed({ app_index, store.app_usage }, apps.recent, {})
-- "Workspace 2", or a named one's own name, such as "Stash".
local places = mantle.workspaces:map(function(workspaces)
    local names = {}
    for _, output in ipairs(workspaces.outputs) do
        for _, workspace in ipairs(output.workspaces) do
            local name = workspace.name or tostring(workspace.number)
            names[workspace.id] = name:match("^%d+$") and "Workspace " .. name or util.humanize(name)
        end
    end
    return names
end, {})
local here = computed({ mantle.workspaces, places }, function(workspaces, names)
    local output = util.find(workspaces.outputs, function(item) return item.focused_workspace ~= nil end)
    return output and names[output.focused_workspace] or ""
end, "")
-- The window in use first, then the one before it, and so on.
local windows = computed({ mantle.windows, mantle.applications, places }, function(open, applications, names)
    local recent = { table.unpack(open.windows) }
    table.sort(recent, function(left, right) return left.focus_order < right.focus_order end)
    return util.map(recent, function(window)
        local app = util.app_entry(applications, window.app_id)
        local app_name = app and app.name or window.app_id
        local name = window.title ~= "" and window.title or app_name
        -- Most titles end in the app's name, which stands dim beside it: "Inbox - Mozilla Thunderbird" is "Inbox".
        local head, tail = name:match("^(.+) [%-\u{2013}\u{2014}]+ (.-)$")
        if head and tail:lower():find(app_name:lower(), 1, true) then name = head end
        local note = not name:lower():find(app_name:lower(), 1, true) and app_name or nil
        local place = names[window.workspace_id]
        return search.prepare({
            id = "window:" .. window.id,
            window = window,
            name = name,
            note = note,
            place = place,
            -- The line under its title on the Windows tab: "Files, workspace 2".
            where = note and place and note .. ", " .. place:gsub("^Workspace", "workspace") or note or place,
        }, window.title, { app_name }, 0.3)
    end)
end, {})
-- Where their tab starts, so Enter goes back: the window used before the one in use, or the last one used from a
-- workspace without any.
local previous = computed({ windows, here }, function(open, workspace)
    local back = open[1] and (open[1].place ~= workspace and open[1] or open[2])
    return back and back.id or ""
end, "")
local pictured = mantle.workspaces:map(function(workspaces) return window_tile.pictured(workspaces) end, false)
-- Prepared once; the lists below only pick from them.
local action_items = {}
for index, action in ipairs(actions.list) do
    local page = action.kind == "page"
    local words = search.words(action.words)
    words[#words + 1] = page and action.name .. " settings" or action.name
    action_items[action.id] = search.prepare({
        id = "action:" .. action.id,
        action = action,
        name = action.name,
        careful = action.careful,
        family = page and "settings" or nil,
    }, action.name, words, page and 0.47 or 0.6 - index / 1000)
end
local WALLPAPER_TAB = search.prepare(
    { id = "tab:wallpapers", name = "Wallpapers", note = "Pictures for the desktop", icon = icons.wallpaper },
    "Wallpapers", { "background", "picture", "change wallpaper" }, 0.45)

-- The same item without its kind beside it, where the heading already says it.
local plain_items = {}
for id, item in pairs(action_items) do
    plain_items[id] = util.with(item, "plain", true)
end

local function first(items, count)
    return { table.unpack(items, 1, math.min(#items, count)) }
end

-- What Settings names as the actions do. "Change wallpaper" is the Wallpapers tab.
local offered = { ["Change wallpaper"] = true }
for _, action in ipairs(actions.list) do
    if action.kind == "action" then offered[action.name] = true end
end

---The settings a query names that no action offers and that show now, and those a page's result would light, by its id.
local function find_settings(text)
    local out, leads, seen = {}, {}, {}
    -- Two letters start half of all words.
    if #text < 3 then return out, leads end
    for _, entry in ipairs(settings.find(text)) do
        if entry.row and not offered[entry.name] and not (entry.needs and entry.needs()) then
            local item = {
                id = "setting:" .. entry.page .. "/" .. entry.name,
                name = entry.name,
                icon = entry.icon,
                note = "Settings, " .. settings.PAGES[entry.page].name,
                verb = entry.run and entry.name or "Open " .. settings.PAGES[entry.page].name .. " settings",
                setting = entry,
            }
            out[#out + 1] = item
            if not seen[entry.page] and not entry.run then leads["action:settings-" .. entry.page] = item end
        end
        if entry.page then seen[entry.page] = true end
    end
    return out, leads
end

local LEFT = { "Power", "Screen", "Settings" }
local RIGHT = { "Switches", "Look", "System", "Phone" }
local QUICK = { "stop-recording", "screenshot-region", "record-region", "screenshot", "lock", "dnd", "awake", "mute",
    "random-wallpaper" }

local function web_item(answer)
    return util.with(answer, "id", "web")
end

---What a typed query finds under Everything: an address or an answer, then what fits best, the settings by that
---name, what it takes care not to lead with, and a web search.
local function find_everything(text, index, open, available, rates, updated_at, today)
    local entries = util.concat(
        util.concat(index, util.map(available, function(action) return action_items[action.id] end)), open)
    entries[#entries + 1] = WALLPAPER_TAB
    local found, late, best = search.rank(entries, text)
    local link = web.claims(text)
    -- A bare currency code yields to a name that starts with it.
    local money = currency.claims(text, rates, updated_at, best < 5, today)
    local answer = money or calc.claims(text)
    local out = {}
    if link.address then out[1] = web_item(link) end
    for at, each in ipairs(answer and util.concat({ answer }, answer.more) or {}) do
        out[#out + 1] = util.with(each, "id", "answer:" .. at)
    end
    local room = math.max(0, 8 - #out)
    local named, leads = find_settings(text)
    local placed = {}
    found = util.map(found, function(item)
        local lead = leads[item.id]
        if lead then placed[lead] = true end
        return lead or item
    end)
    named = first(util.filter(named, function(item) return not placed[item] end), 3)
    out = util.concat(out, first(util.concat(found, named), room))
    local nothing = #out == 0
    if nothing then out[1] = web_item(link) end
    table.move(late, 1, math.min(#late, 3), #out + 1, out)
    if not nothing and not link.address and (money or not answer) then out[#out + 1] = web_item(link) end
    return out
end

-- File names join their words with dashes and underscores; what is typed has spaces.
local function spaced(name)
    return (name:gsub("[-_]", " "))
end

local function pictures(folder, needle)
    local out = {}
    needle = spaced(needle)
    for _, entry in ipairs(folder.entries) do
        local name = spaced(entry.name)
        if name:lower():find(needle, 1, true) then
            out[#out + 1] = { id = "picture:" .. entry.path, path = entry.path, name = name:gsub("%.%w+$", "") }
        end
    end
    return out
end

local function groups_of(names, available)
    return util.map(names, function(name)
        local items = {}
        for _, action in ipairs(available) do
            if action.group == name then items[#items + 1] = plain_items[action.id] end
        end
        return { title = name, items = items }
    end)
end

local FILL = {}
function FILL.everything(sheet, text, found)
    if text ~= "" then
        return sheet:results(find_everything(text, found.apps, found.windows, found.actions, found.rates,
            found.updated_at, found.today))
    end
    local recent = first(found.recent, layout.TILES)
    if #found.apps > 0 then
        sheet:label(#recent > 0 and "Recent" or "Apps")
        sheet:tiles(#recent > 0 and recent or first(found.apps, layout.TILES))
    end
    sheet:label("Quick actions")
    sheet:pairs(util.map(util.filter(QUICK, function(id)
        return util.find(found.actions, function(action) return action.id == id end) ~= nil
    end), function(id) return plain_items[id] end))
    if #found.windows > 0 then
        sheet:label("Open windows")
        sheet:pairs(found.windows)
    end
end

function FILL.apps(sheet, text, found)
    sheet:tiles(text == "" and found.apps or (search.rank(found.apps, text)))
end

function FILL.windows(sheet, text, found)
    if text ~= "" then
        return sheet:windows({ { items = (search.rank(found.windows, text)) } }, found.pictured)
    end
    -- One group to a workspace, the one used last first.
    local groups, by_title = {}, {}
    for _, item in ipairs(found.windows) do
        local title = item.place or "Other windows"
        if not by_title[title] then
            by_title[title] = { title = title, items = {} }
            groups[#groups + 1] = by_title[title]
        end
        table.insert(by_title[title].items, util.with(item, "where", item.note))
    end
    sheet:windows(groups, found.pictured)
end

function FILL.actions(sheet, text, found)
    if text == "" then
        return sheet:columns({ groups_of(LEFT, found.actions), groups_of(RIGHT, found.actions) })
    end
    local fitting, late = search.rank(
        util.map(util.filter(found.actions, function(action) return action.group ~= "" end),
            function(action) return (action.kind == "page" and action_items or plain_items)[action.id] end), text)
    sheet:rows(util.concat(fitting, late))
end

function FILL.wallpapers(sheet, text, found)
    sheet:pictures(pictures(found.folder, text:lower()))
end

local sheet = computed(
    { tab, trimmed, app_index, recent_apps, windows, actions.available, wallpaper.folder, store.currency_rates,
        store.currency_updated_at, util.today, pictured },
    function(current, text, index, recent, open, available, folder, rates, updated_at, today, live)
        local out = layout.sheet()
        FILL[current](out, text, {
            apps = index,
            recent = recent,
            windows = open,
            actions = available,
            folder = folder,
            rates = rates,
            updated_at = updated_at,
            today = today,
            pictured = live,
        })
        return out:done()
    end, layout.sheet())

local function index_of(cells, id)
    for index, place in ipairs(cells) do
        if place.item.id == id then return index end
    end
end

-- The chosen cell: `selected_id` while it shows, else the first. Windows starts on the one used before, a search in
-- it on its best match. Wallpapers starts on the one in use, or on none
-- when the screens differ or its file is gone: the first would show on every screen, one Enter from staying there.
local place = computed({ sheet, selected_id, tab, wallpaper.current, typed, previous },
    function(now, id, current, in_use, searching, back)
        local on_pictures = current == "wallpapers"
        return now.cells[index_of(now.cells, id) or on_pictures and index_of(now.cells, "picture:" .. in_use)
        or current == "windows" and not searching and index_of(now.cells, back)
        or on_pictures and not searching and 0 or 1]
    end)
local selected = place:map(function(now) return now and now.item.id or "" end)

local nothing = sheet:map(function(now) return #now.cells == 0 end)
-- Only a search shrinks the window, once the typing rests.
local natural = computed({ sheet, nothing }, function(now, none)
    local content = none and theme.panel_empty_height + 2 * theme.spacing.lg or now.height
    return math.min(theme.window_height, theme.modal_header + content + theme.modal_footer)
end)
-- A change of tab is no typing. A frame longer than the height's own wait, which must be over first.
local height = computed({ typed, natural, delay(natural, SETTLE_MS), tab, delay(tab, SETTLE_MS + 32) },
    function(searching, now, settled, current, before)
        return searching and (current ~= before and now or settled) or theme.window_height
    end)

-- What the list has of it: worked out, since a measured size is late while the window grows.
local view_height = height:map(function(total) return total - theme.modal_header - theme.modal_footer end)

-- Keeps the chosen cell clear of both faded edges, from `top` or where the list stands.
local function reveal(now, top)
    local room = theme.spacing.xl
    top = top or SCROLL:get()
    -- Where a search is taking the window, not where it still stands.
    local shown = (typed:get() and natural:get() or theme.window_height) - theme.modal_header - theme.modal_footer
    if now.y + now.height > top + shown - room then
        SCROLL:scroll_to(math.min(now.y + now.height + room, sheet:get().height) - shown)
    elseif now.y < top + room then
        -- The first line comes with its label.
        SCROLL:scroll_to(now.y > theme.section_header_height + 2 * room and now.y - room or 0)
    end
end

local function disarm()
    armed:set("")
    asking:set(false)
    power.refused:set({})
end
-- Behind the lock nobody sees the seconds run.
mantle.lock:on_change(function(state)
    if state.active then disarm() end
end)
-- An update that ended has nothing left to ask about.
power.blocked_by_update:on_change(function(count)
    if not count and asking:get() and not power.refused:get().title then disarm() end
end)

local message_timer
local function forget_message()
    if message_timer then
        message_timer:cancel()
        message_timer = nil
    end
    message:set("")
    undo:set({})
end
local function say(words, back)
    forget_message()
    message:set(words)
    undo:set(back or {})
    message_timer = timer(MESSAGE_MS, forget_message)
end
-- A changed wallpaper or accent reloads the shell, which drops the timer but keeps the words.
if message:get() ~= "" then
    message_timer = timer(MESSAGE_MS, forget_message)
end

local function select_item(id)
    if id ~= selected:get() then
        disarm()
        forget_message()
    end
    selected_id:set(id)
end

local function close()
    if showing:get() then
        ui_state.active_modal:set("")
    end
end

-- Where the pointer came in, or was when a key last moved the plate or changed the list: a tile that comes under a
-- pointer at rest, or one that was only nudged, is not chosen.
local still_at
local function moved(at)
    return not still_at or math.abs(at.x - still_at.x) + math.abs(at.y - still_at.y) > theme.spacing.sm
end

local function start_over(target, text)
    still_at = ui_state.modal_pointer:get()
    disarm()
    forget_message()
    menu_id:set("")
    tab:set(target)
    query:set(text)
    selected_id:set("")
    starts:set(starts:get() + 1)
    SCROLL:scroll_to(0)
    -- The wallpaper in use may be far down.
    local now = place:get()
    if now then reveal(now, 0) end
end

local function choose_tab(target)
    start_over(target, query:get())
    ui_state.active_modal:set(target == "wallpapers" and WALLPAPERS or KIND)
    search_focus:request()
end

-- Every open starts its search anew. On close it would refill the sheet while the window fades out.
ui_state.active_modal:on_change(function(kind, before)
    if not OURS[kind] then
        disarm()
        menu_id:set("")
        return
    end
    local on_wallpapers = tab:get() == "wallpapers"
    if not OURS[before] then
        local target = kind == WALLPAPERS and "wallpapers" or "everything"
        home:set(target)
        local text = ui_state.launcher_text:get()
        ui_state.launcher_text:set("")
        start_over(target, text)
        search_focus:set_text(text)
    elseif (kind == WALLPAPERS) ~= on_wallpapers then
        -- Its own key while it is open: Escape no longer goes back to the tab it left.
        local target = kind == WALLPAPERS and "wallpapers" or "everything"
        home:set(target)
        start_over(target, query:get())
    end
end)

-- The picture the plate is on shows on the desktop until another one does, or the launcher goes.
local tried = computed({ ui_state.active_modal, place, wallpaper.current }, function(kind, now, in_use)
    local path = kind == WALLPAPERS and now and now.item.path
    return path and path ~= in_use and path or ""
end)
-- Read again, not taken from the change: on opening it still names the last picture tried, until `start_over` above.
tried:on_change(function() wallpaper.preview:set(tried:get()) end)

local function count_launch(id)
    -- Counted once the window is gone: a new count reorders the tiles under the fade.
    timer(GONE_MS, function()
        local usage = store.app_usage:get()
        local count = usage[id] and usage[id].count or 0
        store:set("app_usage", util.with(usage, id, { count = count + 1, last = os.time() }))
    end)
end

local function run_action(item)
    local action = item.action
    local refused = armed:get() == item.id and power.refused:get() or {}
    if action.danger or refused.title then
        if armed:get() ~= item.id then
            asking:set(power.blocked_by_update:get() ~= false)
            deadline:set(mantle.clock:now() + COUNTDOWN)
            armed:set(item.id)
            return
        elseif mantle.clock:now() - (deadline:get() - COUNTDOWN) < ARM_GUARD then
            return
        elseif asking:get() and not refused.title then
            deadline:set(mantle.clock:now() + COUNTDOWN)
            asking:set(false)
            return
        end
        disarm()
    end
    if action.power then
        return power.run(action.power, function(problem)
            if not problem then return close() end
            if not showing:get() then return end
            power.refused:set(problem)
            deadline:set(mantle.clock:now() + COUNTDOWN)
            asking:set(true)
            armed:set(item.id)
        end, refused.anyway)
    end
    if action.after_close then
        close()
        timer(GONE_MS, function() action.run("") end)
        return
    end
    local words, back = action.run(trimmed:get())
    if words then
        return say(words, back)
    elseif action.kind == "action" and action.id ~= "updates" then
        close()
    end
end

local function run(item)
    -- The window still takes clicks and Enter while it fades out.
    if not showing:get() then
        return
    elseif not item then
        -- Wallpapers with none chosen.
        if #sheet:get().cells > 0 then close() end
        return
    end
    select_item(item.id)
    if item.action then
        run_action(item)
    elseif item.app then
        mantle.applications:launch(item.app.id)
        count_launch(item.app.id)
        close()
    elseif item.setting then
        -- One that acts closes only the Settings window itself.
        if item.setting.run then close() end
        settings.go(item.setting)
    elseif item.window then
        timer(GONE_MS, function() mantle.windows:focus(item.window.id) end)
        close()
    elseif item.path then
        if item.path == wallpaper.current:get() then
            return close()
        end
        local before = store.wallpapers:get()
        wallpaper.set(wallpaper.targets(), item.path)
        say(item.name .. " is on your desktop", { wallpapers = before })
    elseif item.payload then
        -- A Wayland selection lives as long as its owner, and a `process.run` child is reaped with its Renderer,
        -- taking the clipboard with it.
        process.detach("wl-copy", { "--", item.payload })
        close()
    elseif item.url then
        mantle.applications:open_url(item.url)
        close()
    else
        search_focus:set_text("")
        query:set("")
        choose_tab("wallpapers")
    end
end

local seconds = computed({ mantle.clock, deadline }, function(system, at)
    return math.max(0, math.min(COUNTDOWN, math.ceil(at - system.monotonic)))
end, COUNTDOWN)
mantle.clock:on_change(function(system)
    if armed:get() == "" or asking:get() or system.monotonic < deadline:get() then
        return
    elseif not showing:get() then
        return disarm()
    end
    local item = util.find(sheet:get().cells, function(now) return now.item.id == armed:get() end)
    if item then run(item.item) else disarm() end
end)

-- An app's own actions, then the plain one unless it has its own.
local function offers_of(app)
    local own = util.map(app.actions, function(offer) return { key = offer.key, name = offer.name } end)
    local has_window = util.find(own, function(offer) return offer.name:lower():find("new window", 1, true) end)
    return has_window and own or util.concat(own, { { name = "Open new window" } })
end
local menu_place = computed({ sheet, menu_id }, function(now, id)
    return id ~= "" and now.cells[index_of(now.cells, id)] or nil
end)

local function open_menu(item)
    select_item(item.id)
    menu_at:set(1)
    menu_id:set(item.id)
end
local function run_offer(app, offer)
    menu_id:set("")
    if offer.key then
        mantle.applications:launch_action(app.id, offer.key)
    else
        mantle.applications:launch(app.id)
    end
    count_launch(app.id)
    close()
end

local rest_timer
local over
local function rest()
    if rest_timer then rest_timer:cancel() end
    rest_timer = over and timer(REST_MS, function()
        rest_timer = nil
        local at = ui_state.modal_pointer:get()
        if over and at and previewing:get() and moved(at) then
            select_item(over.id)
        end
    end) or nil
end
local function point(item, inside)
    if inside then
        over = item
    elseif over == item then
        over = nil
    end
    rest()
end
ui_state.modal_pointer:map(function(at) return at end):on_change(function(at, before)
    if before == nil then
        still_at = at
    elseif at and over and not rest_timer and over.id ~= selected:get() then
        -- It came to rest on this one before it moved.
        rest()
    end
end)

local function move(target)
    if target then
        still_at = ui_state.modal_pointer:get()
        select_item(target.item.id)
        reveal(target)
    end
end

local PAGE_ROWS = 3
local function on_key(press)
    -- A fading field still has the keyboard, and Escape is then for what replaced it.
    if not showing:get() then return false end
    local key = press.name
    local open = menu_place:get()
    if open then
        local offers = offers_of(open.item.app)
        if key == "Up" or key == "Down" then
            menu_at:set((menu_at:get() - 1 + (key == "Down" and 1 or -1)) % #offers + 1)
        elseif key == "Escape" or key == "Left" then
            menu_id:set("")
        elseif key ~= "Tab" and key ~= "ISO_Left_Tab" and key ~= "Right" then
            -- Enter comes through `on_submit`; anything typed goes on in the search.
            return false
        end
        return true
    end
    local cells = sheet:get().cells
    local now = place:get()
    local at = now and index_of(cells, now.item.id)
    if key == "Escape" then
        if armed:get() ~= "" then
            disarm()
        elseif query:get() ~= "" then
            search_focus:set_text("")
            start_over(tab:get(), "")
        elseif tab:get() ~= home:get() then
            choose_tab(home:get())
        else
            close()
        end
    elseif key == "Tab" or key == "ISO_Left_Tab" then
        for index, name in ipairs(TABS) do
            if name == tab:get() then
                choose_tab(TABS[(index - 1 + (key == "Tab" and 1 or -1)) % #TABS + 1])
                break
            end
        end
    elseif not at then
        if not cells[1] or key ~= "Up" and key ~= "Down" and key ~= "Left" and key ~= "Right" then return false end
        move(cells[1])
    elseif key == "Right" and now.item.app and press.modifiers.alt then
        open_menu(now.item)
    elseif key == "Up" or key == "Down" then
        move(cells[layout.step(cells, at, key)])
    elseif key == "Left" or key == "Right" then
        -- One wide line has nothing beside it, so the arrow is the text's.
        if now.width >= layout.WIDE then return false end
        move(cells[layout.step(cells, at, key)])
    elseif key == "Page_Up" or key == "Page_Down" then
        local target = at
        for _ = 1, PAGE_ROWS do
            target = layout.step(cells, target, key == "Page_Up" and "Up" or "Down") or target
        end
        move(cells[target])
    elseif key == "Home" or key == "End" then
        move(cells[key == "Home" and 1 or #cells])
        -- The last cell may stand higher than the end of the column beside it.
        if key == "End" then SCROLL:scroll_to(math.max(0, sheet:get().height - view_height:get())) end
    else
        return false
    end
    return true
end

-- Enter empties the field after `on_submit`; this puts the text back, and the next open blanks it.
local kept
local field = textfield {
    id = "launcher_input",
    accessible_name = "Search",
    focus_target = search_focus,
    initial_text = query,
    -- Above the longest link that opens, so a longer one is refused, not cut.
    max_length = 4096,
    width = "fill",
    height = "fill",
    autofocus = true,
    focus_ring = false,
    font_size = theme.font.lg,
    font_variations = { opsz = 32 },
    foreground = theme.FG,
    placeholder_color = theme.DIM,
    placeholder = tab:map(function(current) return HINTS[current] end),
    -- `on_key` takes Escape in steps.
    escape = "pass",
    on_change = function(text)
        text, kept = kept or text, nil
        -- Enter reports its emptied field after it closed the launcher.
        if not showing:get() or text == query:get() then
            return
        end
        start_over(tab:get(), text)
    end,
    on_submit = function(text)
        local open = menu_place:get()
        if open then
            run_offer(open.item.app, offers_of(open.item.app)[menu_at:get()])
        else
            local now = place:get()
            run(now and now.item)
        end
        text = query:get()
        kept = text ~= "" and text or nil
        search_focus:set_text(text)
    end,
    on_key = on_key,
}

local header = row {
    width = "fill",
    height = theme.modal_header,
    align_v = "center",
    spacing = theme.spacing.sm,
    padding = { left = theme.spacing.xl, right = theme.spacing.xl },
    children = {
        glyph(icons.search, theme.FG, theme.icon.lg, { align_v = "center", width = theme.icon.lg + theme.spacing.xs }),
        field,
        segmented {
            slot = "launcher-tab",
            hug = true,
            options = TABS,
            value = tab,
            format = util.humanize,
            on_select = choose_tab,
        },
    },
}

local hands = {
    selected = selected,
    armed = armed,
    asking = asking,
    seconds = seconds,
    total = COUNTDOWN,
    run = run,
    select = select_item,
    more = open_menu,
    say = say,
    disarm = disarm,
    point = point,
}

---@param line LauncherLine
local function line_node(line)
    local children = {}
    for _, label in ipairs(line.labels) do
        children[#children + 1] = rect {
            width = label.width,
            margin = { left = label.x, top = label.y },
            children = { section_header(label.text) },
        }
    end
    for _, now in ipairs(line.cells) do
        children[#children + 1] = rect {
            width = now.width,
            height = now.height,
            margin = { left = now.x, top = now.y - line.top },
            children = { draw[now.look](now.item, now, hands) },
        }
    end
    return rect { width = "fill", height = line.height, children = children }
end

local results = list {
    width = "fill",
    height = "fill",
    scroll = SCROLL,
    animate = util.choose(pulse(starts, JUMP_MS), {}, { scroll = theme.scroll_ease }),
    items = sheet:map(function(now) return now.lines end),
    each = line_node,
    key = function(line) return line.key end,
}
local area = fade(results,
    { name = "launcher_results", content = sheet:map(function(now) return now.height end), height = view_height })
-- The sheet's own places start at the ground's edge and hold the room above and below.
results.padding = { top = theme.spacing.lg, bottom = theme.spacing.md }
area.height, area.clip, area.margin = "fill", "box", nil
-- A tab and a search in it each have their own plate, which starts where it belongs, and their own list: one list
-- guesses the lines it has not built from the height of the lines it held before, and leaves a hole.
local view_id = computed({ tab, typed }, function(current, searching)
    return current .. (searching and "-search" or "")
end)

local function plate_of(name, fallback)
    return place:map(function(now) return now and now[name] or fallback end)
end
-- Moved by the scroll at once and by a choice in its own time, so two boxes.
local plate = rect {
    width = "fill",
    height = "fill",
    hittable = false,
    translate = SCROLL:map(function(offset) return { y = -offset } end),
    children = view_id:map(function(id)
        return { rect {
            id = "plate-" .. id,
            visible = computed({ place, armed }, function(now, waiting)
                return now ~= nil and now.item.id ~= waiting
            end),
            translate = place:map(function(now) return { x = now and now.x or 0, y = now and now.y or 0 } end),
            width = plate_of("width", 0),
            height = plate_of("height", 0),
            radius = place:map(function(now)
                return (now and (now.look == "window" or now.look == "picture")) and
                    theme.radius.md + theme.spacing.xs or
                    theme.radius.md
            end),
            -- A picture hides all but the edge, so there it is a ring.
            background = place:map(function(now)
                return now and now.look == "picture" and theme.CLEAR or theme.ACCENT_LIGHT
            end),
            ring = place:map(function(now)
                return draw.picture_ring(now and now.look == "picture" and theme.ACCENT or theme.CLEAR)
            end),
            animate = { translate = theme.motion.plate, width = theme.motion.plate, height = theme.motion.plate },
        } }
    end),
}
area.children = view_id:map(function(id) return { plate, util.with(results, "id", "results-" .. id) } end)

local EMPTY = {
    apps = "No app matches",
    windows = "No window matches",
    actions = "No action matches",
    wallpapers = "No wallpaper matches",
}
local loading = computed({ tab, wallpaper.folder }, function(current, folder)
    return current == "wallpapers" and not folder.ready
end)
local empty = computed({ tab, typed, wallpaper.folder }, function(current, searching, folder)
    if current == "wallpapers" and folder.error then
        return { icon = icons.warning, words = string.format("Cannot read %s: %s", wallpaper.FOLDER, folder.error) }
    elseif current == "wallpapers" and #folder.entries == 0 then
        return { icon = icons.wallpaper, words = "No pictures in " .. wallpaper.FOLDER }
    elseif current == "windows" and not searching then
        return { icon = icons.windows, words = "No open windows" }
    end
    return { icon = icons.search, words = EMPTY[current] or "" }
end)

local function verb_of(item)
    local action = item.action
    if action then
        if armed:get() == item.id then
            return power.refused:get().anyway == false and "Try again"
                or action.name .. (asking:get() and " anyway" or " now")
        elseif action.danger then
            return action.name .. " in " .. COUNTDOWN .. " s"
        elseif action.verb then
            return type(action.verb) == "function" and action.verb() or action.verb --[[@as string]]
        end
        return action.kind == "panel" and "Open " .. action.name or action.name
    elseif item.app then
        return "Open " .. item.name
    elseif item.window then
        return "Switch to " .. item.name
    elseif item.path then
        return item.path == wallpaper.current:get() and item.name .. " is in use" or "Keep " .. item.name
    end
    return item.payload and "Copy " .. item.name or item.verb or "Show wallpapers"
end
-- What Enter does. The reads inside are tracked, so it follows an action's own state.
local verb = computed({ place, menu_place, menu_at }, function(now, open, at)
    local offer = open and offers_of(open.item.app)[at]
    if offer then return offer.name end
    return now and verb_of(now.item) or "Close"
end)
local quiet = message:map(function(words) return words == "" end)
local on_wallpapers = util.is(tab, "wallpapers")
-- A wallpaper's name takes what the other key leaves, which then stays put from one to the next.
local verb_width = on_wallpapers:map(function(on) return on and "fill" or nil end)

-- A countdown whose row is scrolled out of sight moves to the footer.
local counting_away = computed({ armed, asking, place, SCROLL, view_height }, function(id, asks, now, top, shown)
    if id == "" or asks or not now then return false end
    local middle = now.y + now.height / 2
    return middle < top or middle > top + shown
end)

local function hint(key, words, visible)
    return row {
        visible = visible,
        align_v = "center",
        spacing = theme.spacing.sm,
        children = { chip(key, "key"), cell(words, theme.DIM, nil, { align_v = "center" }) },
    }
end

local footer = row {
    width = "fill",
    height = theme.modal_footer,
    align_v = "center",
    spacing = theme.spacing.sm,
    padding = { left = theme.spacing.xl, right = theme.spacing.xl },
    background = theme.SHADE,
    children = {
        row {
            visible = computed({ quiet, nothing }, function(on, none) return on and not none end),
            width = "fill",
            align_v = "center",
            spacing = theme.spacing.lg,
            children = {
                row {
                    width = verb_width,
                    align_v = "center",
                    spacing = theme.spacing.sm,
                    children = {
                        chip("Enter", "key", { visible = computed({ place, wallpaper.current }, function(now, in_use)
                            return not now or now.item.path ~= in_use
                        end) }),
                        cell(verb, theme.FG, nil, {
                            align_v = "center",
                            width = verb_width,
                            max_width = math.floor(theme.modal_width / 2),
                        }),
                    },
                },
                hint("Alt →", "More",
                    computed({ place, menu_place }, function(now, open)
                        return now ~= nil and now.item.app ~= nil and not open
                    end)),
                hint("Esc", "Put the old one back", computed({ on_wallpapers, wallpaper.preview }, function(on, path)
                    return on and path ~= ""
                end)),
            },
        },
        hint("Esc", "Clear the search",
            computed({ quiet, nothing, typed }, function(on, none, searching) return on and none and searching end)),
        row {
            visible = message:map(function(words) return words ~= "" end),
            width = "fill",
            align_v = "center",
            spacing = theme.spacing.xs,
            children = {
                glyph(icons.check, theme.FG, theme.icon.sm, { align_v = "center" }),
                cell(message, theme.FG, nil, { width = "fill", align_v = "center" }),
            },
        },
        rect { width = "fill", visible = computed({ quiet, nothing }, function(on, none) return on and none end) },
        row {
            visible = counting_away,
            align_v = "center",
            spacing = theme.spacing.sm,
            children = {
                cell(computed({ place, seconds }, function(now, left)
                    local action = now and now.item.action
                    return action and action.danger and action.danger .. " in " .. left or ""
                end), theme.RED, nil, { bold = true, align_v = "center" }),
                action_button("Cancel", disarm, "launcher-away-cancel"),
            },
        },
        action_button("Undo", function()
            local back = undo:get()
            if back.wallpapers then store:set("wallpapers", back.wallpapers) end
            if back.notifications and notification_state.can_undo:get() then notification_state.undo() end
            forget_message()
            selected_id:set("")
        end, "launcher-undo", { visible = computed({ undo, notification_state.can_undo }, function(back, undoable)
            return back.wallpapers ~= nil or back.notifications == true and undoable
        end) }),
        action_button(util.choose(on_wallpapers, "Appearance settings", "Settings"), function()
            settings.open(on_wallpapers:get() and "appearance" or settings.page:get())
        end, "launcher-settings", { glyph = icons.settings }),
    },
}

local body = {
    header,
    rect { width = "fill", height = theme.border_width, background = theme.LINE, margin = { bottom = -theme.border_width } },
    rect {
        width = "fill",
        height = "fill",
        padding = { left = theme.spacing.xl - theme.spacing.md, right = theme.spacing.xl - theme.spacing.md },
        children = {
            area,
            panel_empty_state(empty:map(function(now) return now.words end), computed({ nothing, loading }, function(
                    none, busy)
                    return none and not busy
                end),
                { icon = empty:map(function(now) return now.icon end) }),
            panel_empty_state("Loading wallpapers…", loading, { icon = spinner(loading, theme.icon.xl) }),
        },
    },
    footer,
}

local MENU_WIDTH = theme.tray_menu_width
local function menu_node(now)
    local app = now.item.app
    local offers = offers_of(app)
    local rows = { cell(util.name(app.name), theme.DIM, theme.font.xs, { width = "fill" }) }
    rows[1].margin = {
        left = theme.spacing.sm,
        right = theme.spacing.sm,
        top = theme.spacing.xs,
        bottom = theme.spacing
            .xs
    }
    for index, offer in ipairs(offers) do
        local chosen = util.is(menu_at, index)
        rows[#rows + 1] = rect {
            width = "fill",
            height = theme.control.md,
            radius = theme.radius.sm,
            padding = { left = theme.spacing.sm, right = theme.spacing.sm },
            hover = hover("launcher-offer-" .. index),
            background = util.choose(chosen, theme.ACCENT_LIGHT, theme.CLEAR),
            on_hover = function(inside) if inside then menu_at:set(index) end end,
            on_click = util.on_left(function() run_offer(app, offer) end),
            children = { cell(offer.name, theme.FG, nil, { width = "fill", align_v = "center" }) },
        }
    end
    local tall = #offers * theme.control.md + theme.font.xs * 2 + 2 * theme.spacing.xs
    return column {
        id = "launcher-menu",
        width = MENU_WIDTH,
        translate = computed({ geometry("modal_glass"), geometry("modal_host"), SCROLL }, function(glass, host, offset)
            local top = glass.y + theme.modal_header + now.y - offset
            local below = top + now.height + theme.spacing.xs
            return {
                -- At the end of a line, clear of the footer's Enter hint, and never past the sheet's edge.
                x = glass.x + theme.spacing.xl - theme.spacing.md +
                    math.min(now.x + math.max(0, now.width - MENU_WIDTH), layout.WIDE - MENU_WIDTH),
                y = below + tall <= host.y + host.height and below or top - tall - theme.spacing.xs,
            }
        end),
        padding = theme.spacing.xs,
        radius = theme.radius.md,
        background = theme.POP,
        shadows = { { color = theme.LAUNCHER_SHADOW, blur = theme.spacing.xl, offset = { x = 0, y = theme.spacing.sm } } },
        opacity = 1,
        animate = { opacity = { duration = theme.motion.tooltip_open, from = 0 }, exit = { duration = theme.motion.tooltip_close, opacity = 0 } },
        on_click = function() search_focus:request() end,
        cursor = "default",
        children = rows,
    }
end
-- Over the window rather than in it, which would cut it. A click beside it only closes it.
local overlay = menu_place:map(function(now)
    return now and { rect {
        id = "launcher-menu-catcher",
        width = "fill",
        height = "fill",
        cursor = "default",
        on_click = function()
            menu_id:set("")
            search_focus:request()
        end,
        children = { menu_node(now) },
    } } or {}
end)

local function window(kind)
    return {
        kind = kind,
        id = KIND,
        width = theme.modal_width,
        height = height,
        body = body,
        focus = search_focus,
        overlay = overlay,
        clear = kind == WALLPAPERS,
    }
end
return { search = window(KIND), wallpapers = window(WALLPAPERS) }

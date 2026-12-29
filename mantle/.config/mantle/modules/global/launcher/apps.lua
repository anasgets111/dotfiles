-- The installed apps as search entries, prepared once per change of the desktop entries: lowering their words on
-- every keystroke overran the 2.5ms budget on a 4-core laptop.
local search = require("modules.global.launcher.search")

local M = {}

local made_from, index
---The engine runs a signal's function again on every read, and several signals read this one: the same payload gives
---the same list.
function M.index(applications)
    if applications == made_from then return index end
    made_from, index = applications, {}
    for _, app in ipairs(applications.entries) do
        if not app.no_display then
            local words = { app.generic_name or "", (app.id:gsub("%.desktop$", "")) }
            table.move(app.keywords, 1, #app.keywords, 3, words)
            index[#index + 1] = search.prepare({
                id = "app:" .. app.id,
                app = app,
                name = app.name,
                note = "App",
                loose = true,
            }, app.name, words, 0.7)
        end
    end
    table.sort(index, function(left, right) return left.search_name < right.search_name end)
    return index
end

-- Launch count plus a stepped recency bonus: a log keeps a hundred launches from burying last
-- hour's, and the steps need no decay job.
-- ponytail: recency can lag while the launcher sits idle. Feed an hourly clock if it matters.
---Copies the launch counts onto the entries, which break ties, and returns the apps opened before, best first.
function M.recent(index, usage)
    local now, used = os.time(), {}
    for _, entry in ipairs(index) do
        local opened = usage[entry.app.id]
        entry.usage = 0
        if opened then
            local age = now - opened.last
            local recency = age < 3600 and 8 or age < 86400 and 6 or age < 604800 and 4 or age < 2592000 and 2 or 0
            entry.usage = math.log(opened.count + 1, 2) + recency
            used[#used + 1] = entry
        end
    end
    table.sort(used, function(left, right)
        if left.usage ~= right.usage then return left.usage > right.usage end
        return left.search_name < right.search_name
    end)
    return used
end

return M

-- What can be done here, for whatever searches or lists it. Each feature adds its own with `add`, in the file that
-- does the work, so its name, state and what runs it are written once. No nodes.
local util = require("lib.util")

---@class Action
---@field id string
---@field name string
---@field words string Comma-separated words that also find it.
---@field group ""|"Power"|"Switches"|"Screen"|"System"|"Look"|"Phone"|"Settings" The heading on the Actions tab, or
--- `""` for one only a search shows.
---@field at integer Its place in the group.
---@field kind? "action"|"panel"|"page" What it is called in a list of results. Default "action". Settings' search
--- lists the panels too.
---@field icon? string A `config/icons.lua` glyph.
---@field capture? string[] `components/capture_icon.lua`'s frame and content, in place of `icon`.
---@field on? Signal<boolean> An On/Off pill, which `toggle` flips.
---@field toggle? fun() Default `run`.
---@field state? Signal<string> The pill's words, where it has more states than On and Off.
---@field value? Signal<string> How it stands, in words.
---@field swatch? Signal<Color> How it stands, as a colour.
---@field visible? Signal<boolean> Hides what this machine or moment cannot do.
---@field danger? string Runs only after a countdown that reads "<danger> in 10".
---@field careful? boolean Leads a search only by its own name.
---@field after_close? boolean Runs once the launcher is off the screen, for what would picture it or needs its keys.
---@field verb? string|fun(): string What Enter does. Default its name.
---@field power? "sleep"|"restart"|"power_off"|"log_out" What `lib/power.lua` runs, in place of `run`.
--- What happened, to say while the launcher stays open, and what Undo brings back: `{ wallpapers }` or
--- `{ notifications = true }`. Without words the launcher closes.
---@field run? fun(query: string): string?, table?

-- As the launcher shows them, "" last.
local GROUPS = { Power = 1, Switches = 2, Screen = 3, System = 4, Look = 5, Phone = 6, Settings = 7, [""] = 8 }

local M = {}

---@type Action[]
M.list = {}
local collected = false

---@param action Action
function M.add(action)
    -- The launcher prepares them once, so a later one would never show.
    if collected then error("action `" .. action.id .. "` was added after the launcher collected them", 2) end
    if not GROUPS[action.group] then
        error("action `" .. action.id .. "` has no such group: " .. tostring(action.group),
            2)
    end
    if util.find(M.list, function(other) return other.id == action.id end) then
        error("action `" .. action.id .. "` was added twice", 2)
    end
    action.kind = action.kind or "action"
    M.list[#M.list + 1] = action
end

--- Puts them in order, once every feature is loaded.
---@return Signal<Action[]> # What can run now.
function M.collect()
    collected = true
    table.sort(M.list, function(left, right)
        local mine, other = GROUPS[left.group], GROUPS[right.group]
        if mine ~= other then return mine < other end
        if left.at ~= right.at then return left.at < right.at end
        return left.id < right.id
    end)
    return util.computed_or(util.map(M.list, function(action) return action.visible or true end), function(...)
        local open, out = { ... }, {}
        for index, action in ipairs(M.list) do
            if open[index] then out[#out + 1] = action end
        end
        return out
    end)
end

return M

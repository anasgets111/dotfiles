-- Which apps use the processor and hold the memory, off the control groups systemd starts each one in. Reading them
-- needs no root. Network and drive use has no such count per app.
local util = require("lib.util")

local usage = {}

local ROOT = "/sys/fs/cgroup/"
local SCRIPT = "cd " ..
    ROOT .. " && grep -rsE --include=cpu.stat --include=memory.stat '^(usage_usec|anon) ' user.slice system.slice"

-- A unit's file name as the id of the app in it: `app-Hyprland-zen\x2dbrowser-64490a4d.scope` is `zen-browser`, and
-- `kitty-163487-0.scope` is `kitty`.
local function app_id(unit)
    local name = unit:gsub("%.%w+$", "")
    local pid = name:match("^run%-p(%d+)%-")
    if pid then return tonumber(pid) == mantle.pid and "mantle" or "background job" end
    local compositor = name:match("^wayland%-wm@(.-)%.desktop$")
    if compositor then return compositor end
    name = name:gsub("@.*$", ""):gsub("%-%x%x%x%x%x%x%x%x$", ""):gsub("%-%d+", "")
    if name:sub(1, 4) == "app-" then
        -- The launcher's own name comes first, and the dashes in the app's are escaped.
        name = name:sub(5):match("^[^-]+%-(.+)$") or name:sub(5)
    end
    return (name:gsub("\\x(%x%x)", function(code) return string.char(tonumber(code, 16)) end))
end

-- Commands that share no word with their app's id.
local KNOWN = { zeditor = "dev.zed.Zed" }

---@param id string
function usage.name(id)
    local applications = mantle.applications:get()
    -- `zen-browser` is the command of the app `zen`.
    local app = util.app_entry(applications, KNOWN[id] or id) or util.app_entry(applications, id:match("^[^-]+"))
    local name = app and app.name or util.humanize(id:match("[^.]+$") or id)
    return name:sub(1, 1):upper() .. name:sub(2)
end

---@class AppUse One unit; an app can run in several.
---@field name string
---@field cpu number Microseconds of processor since it started.
---@field memory number Bytes of its own, without files it only reads.

-- `on_done` gets `table<string, AppUse>` by unit path, or nil.
function usage.read(on_done)
    process.capture("sh", { "-c", SCRIPT }, function(text)
        local units = {}
        for path, field, value in (text or ""):gmatch("([^\n:]+)/[%w]+%.stat:(%S+) (%d+)") do
            -- Only the unit itself: a slice and what is inside a unit would count twice.
            local unit = path:match("([^/]+)$")
            if (unit:find("%.scope$") or unit:find("%.service$")) and not path:find("%.scope/")
                and not path:gsub("user@%d+%.service/", ""):find("%.service/") and not unit:find("^user@") then
                local one = units[path] or { name = usage.name(app_id(unit)), cpu = 0, memory = 0 }
                units[path] = one
                one[field == "anon" and "memory" or "cpu"] = tonumber(value)
            end
        end
        on_done(next(units) and units or nil)
    end)
end

-- The app names with the most of `field`, most first. `before` takes off what was there then, unit by unit: a name
-- changes once the list of apps has loaded.
---@param units table<string, AppUse>
---@param field "cpu"|"memory"
---@param before? table<string, AppUse>
---@return { name: string, amount: number }[]
function usage.top(units, field, before)
    local sums, out = {}, {}
    for path, one in pairs(units) do
        local was = before and before[path] and before[path][field] or 0
        -- A unit started again counts from zero.
        sums[one.name] = (sums[one.name] or 0) + math.max(0, one[field] - was)
    end
    for name, amount in pairs(sums) do out[#out + 1] = { name = name, amount = amount } end
    table.sort(out, function(a, b) return a.amount > b.amount or a.amount == b.amount and a.name < b.name end)
    return { out[1], out[2] }
end

return usage

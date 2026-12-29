-- An arithmetic query becomes one row whose Enter copies the result, in floating point.
--
-- `load` is guarded twice: the allowlist admits no identifier, and the empty `_ENV` leaves nothing
-- to reach. `--` and `//` pass the allowlist but Lua reads them as a comment and floor division, so
-- they are refused. Rewrites: `**` to `^`, a leading unary `+` dropped, `N%` to `(N/100)`, and
-- integers gain `.0` because Lua integers wrap (`4294967296*4294967296` would answer 0).
local icons = require("config.icons")
local util = require("lib.util")

local M = {}

local ALLOWED = "^[%d%s%+%-%*/%(%)%.,%%%^]+$"

---@param input string Already trimmed by the launcher.
---@return Answer|nil
function M.claims(input)
    -- "2 x 3", "2 × 3" and "6 ÷ 2" as people type them, and "15% of 200".
    local typed = input
    input = input:lower():gsub("([%d%)])%s*x%s*%f[%d%(%.]", "%1*"):gsub("×", "*"):gsub("÷", "/")
        :gsub("^([%d%.]+)%s*%%%s*of%s+", "%1%%*")
        -- An operator still waiting for its number, so "12*7+" keeps showing 84.
        :gsub("[%s%+%-%*/%^%(x]+$", "")
    if not input:match(ALLOWED) or not input:match("%d") or not input:match("[%+%-%*/%^%%]") then
        return nil
    end
    if input:find("--", 1, true) or input:find("//", 1, true) then
        return nil
    end
    local plain = util.ungroup(input)
    if plain:find(",", 1, true) then
        return nil
    end
    local expression = plain
        :gsub("%*%*", "^")
        :gsub("^%s*%+", "")
        :gsub("%f[%d.]([%d%.]+)%%", "(%1/100)")
        :gsub("[%d%.]+", function(number)
            return number:find(".", 1, true) and number or (number .. ".0")
        end)
    local chunk = load("return " .. expression, "=calc", "t", {})
    if not chunk then
        return nil
    end
    local ok, value = pcall(chunk)
    -- NaN or infinite.
    if not ok or type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then
        return nil
    end
    -- Twelve significant digits; `%g` drops trailing zeros.
    local result = value == math.floor(value) and util.thousands(string.format("%.0f", value))
        or string.format("%.12g", value)
    return {
        icon = icons.calc,
        name = result,
        note = typed,
        payload = result,
    }
end

return M

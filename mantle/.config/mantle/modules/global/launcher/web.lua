-- Hostname-shaped input opens as a link; any other query searches the web.
local icons = require("config.icons")

local M = {}

local ENGINE = "DuckDuckGo"
local SEARCH_URL = "https://duckduckgo.com/?q="
-- `open_url` refuses a longer one.
local MAX_URL = 2048
-- File endings people search for that are no real top-level domain; `.rs`, `.sh`, `.md` and `.py` are.
local FILE_ENDINGS = {
    js = true,
    jsx = true,
    ts = true,
    tsx = true,
    lua = true,
    json = true,
    txt = true,
    conf = true,
    toml = true,
    yaml = true,
    yml = true,
    html = true,
    css = true
}

---@param text string Already trimmed by the launcher.
---@return Answer
function M.claims(text)
    -- An `@` before any path is an email address; `youtube.com/@name` is a link.
    local host = not text:find("%s") and not text:find("^[^/?#]*@") and text:match("^[%w%-]+%.[%w%-%.]+%w") or ""
    local ending = host:match("%.(%a[%w%-]+)$")
    local target = text:match("^https?://[^%s]+$")
        or host:match("^%d+%.%d+%.%d+%.%d+$") and "http://" .. text
        or ending and not FILE_ENDINGS[ending:lower()] and "https://" .. text
    local is_url = target and true or false
    if not is_url then
        target = SEARCH_URL
        for char in text:gmatch(utf8.charpattern) do
            local coded = char:gsub("[^%w%-_%.~]", function(byte)
                return string.format("%%%02X", byte:byte())
            end)
            if #target + #coded > MAX_URL then
                break
            end
            target = target .. coded
        end
    end
    return {
        icon = icons.web,
        name = is_url and target:gsub("^https?://", "") or "Search the web for “" .. text .. "”",
        note = is_url and "Web address" or ENGINE,
        verb = is_url and "Open in the browser" or "Search in the browser",
        url = target,
        address = is_url,
    }
end

return M

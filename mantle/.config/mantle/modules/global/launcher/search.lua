-- How well a query fits a name and the other words people use for it, one score for apps, windows, actions and
-- settings alike, so they rank in one list.
local util = require("lib.util")

local M = {}

local function normal(text)
    return util.trim(text):lower():gsub("color", "colour"):gsub("’", "'")
end
-- Without spaces and signs, so "wifi" finds "Wi-Fi". Letters past ASCII stay.
local function squash(text)
    return (text:gsub("[%s%p]", ""))
end
local function starts(text, needle)
    return text:sub(1, #needle) == needle
end

---@class SearchEntry
---@field weight number Below 1: breaks a tie between kinds.
---@field careful? boolean
---@field family? string What the entry is one of, such as "settings": its start finds them all, ahead of apps with that word.
---@field usage? number

---The words of one entry, prepared once so a keystroke only compares.
---@param entry table Kept, with its search fields added.
---@param name string
---@param words string[]
---@param weight number
function M.prepare(entry, name, words, weight)
    entry.search_name = normal(name)
    entry.search_squashed = squash(entry.search_name)
    entry.weight = weight
    -- All the words as one text, which costs less than a call for each.
    local text = normal(table.concat(words, "\n"))
    local parts, tokens = {}, {}
    for word in text:gmatch("%s*([^\n]+)") do parts[#parts + 1] = word end
    for token in (entry.search_name .. " " .. text):gmatch("[^%s%-_/,:]+") do tokens[#tokens + 1] = token end
    entry.search_words, entry.search_tokens = parts, tokens
    return entry
end

---"a, b" as a list.
function M.words(text)
    local out = {}
    for word in (text or ""):gmatch("[^,;]+") do out[#out + 1] = util.trim(word) end
    return out
end

local function any(items, test)
    for _, item in ipairs(items) do
        if test(item) then return true end
    end
    return false
end

-- The whole name, its start, a whole other word, a word's start, every typed word somewhere, then letters inside
-- the name. `loose` lets an app match on letters in order, as "lbo" finds LibreOffice.
local function score(entry, needle, squashed, parts)
    local name, words = entry.search_name, entry.search_words
    -- Two letters are inside half of all words.
    if #squashed <= 2 then words = {} end
    if name == needle or squashed ~= "" and entry.search_squashed == squashed then
        return 9
    elseif starts(name, needle) or #squashed > 1 and starts(entry.search_squashed, squashed) then
        return 7
    elseif #needle > 2 and entry.family and starts(entry.family, needle) then
        return 7.5
    elseif any(words, function(word) return word == needle end) then
        return 7
    elseif any(words, function(word) return (" " .. word .. " "):find(" " .. needle .. " ", 1, true) end) then
        return 6
    end
    for token in name:gmatch("[^%s%-_/,:]+") do
        if starts(token, needle) then return 5 end
    end
    if #parts > 1 and not any(parts, function(part)
            return not any(entry.search_tokens, function(token) return starts(token, part) end)
        end) then
        return 4
    elseif #words > 0 and any(entry.search_tokens, function(token) return starts(token, needle) end) then
        return 2
    elseif #needle > 2 and name:find(needle, 1, true) then
        return 1.5
    elseif entry.loose and #needle > 1 and fuzzy(name, needle) then
        return 1
    end
end

---Best first. What suspends, restarts or ends something goes apart unless the query is one of its own words.
---@param entries table[]
---@param query string
---@return table[] found, table[] late, number best
function M.rank(entries, query)
    local needle = normal(query)
    local squashed, parts = squash(needle), {}
    for part in needle:gmatch("%S+") do parts[#parts + 1] = part end
    local own_word = #needle > 2
        and not any({ "power", "turn", "sign" }, function(word) return starts(word, needle) end)
    local scored, best = {}, 0
    for index, entry in ipairs(entries) do
        local fit = score(entry, needle, squashed, parts)
        if fit then
            best = math.max(best, fit)
            scored[#scored + 1] = { entry, fit + entry.weight + (entry.usage or 0) / 1000 - index / 1e6 }
        end
    end
    table.sort(scored, function(left, right) return left[2] > right[2] end)
    local found, late = {}, {}
    for _, pair in ipairs(scored) do
        local entry = pair[1]
        local own = not entry.careful or own_word
            and any(entry.search_words, function(word) return starts(word, needle) end)
        table.insert(own and found or late, entry)
    end
    return found, late, best
end

return M

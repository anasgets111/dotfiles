-- "50 usd to egp" becomes the converted amount, which Enter copies, and the same money in the other usual ones.
--
-- Rates come from `util.fetch_json` and are stored in `lib/store.lua`, so a restart inside the day
-- reuses them; staleness is checked on `mantle.clock`'s 1 Hz push, which a reload cannot drop.
-- A query whose target has no rate claims nothing, so nothing shows before the first fetch.
local util = require("lib.util")
local store = require("lib.store")

local M = {}

local REFRESH_SECONDS = 86400
local URL = "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/usd.json"

local SYMBOLS = { ["$"] = "usd", ["€"] = "eur", ["£"] = "gbp", ["¥"] = "jpy", ["₹"] = "inr", ["₿"] = "btc" }

-- Cryptocurrencies have a sign instead of a flag.
local FLAGS = {
    btc = "₿",
    eth = "Ξ",
    ltc = "Ł",
    doge = "Ð",
    xrp = "✕",
    ada = "₳",
    sol = "₴",
    dot = "●",
    usdt = "₮",
    usdc = "₵",
}

-- What people call them, longest first.
local NAMES = {
    { "egyptian pounds?", "egp" }, { "us dollars?", "usd" }, { "dollars?", "usd" }, { "euros?", "eur" },
    { "british pounds?",  "gbp" }, { "pounds?", "gbp" }, { "saudi riyals?", "sar" }, { "riyals?", "sar" }, { "rials?", "sar" },
}

-- The usual ones, shown under the answer: the sign to draw and the name to say.
local USUAL = { "usd", "eur", "gbp", "egp", "sar" }
local MARKS = { usd = "$", eur = "€", gbp = "£", egp = "E£", sar = "SR" }
local TITLES = { usd = "US dollars", eur = "Euros", gbp = "British pounds", egp = "Egyptian pounds", sar = "Saudi riyals" }

-- Matched against a lowercased query, so the word forms need no case class.
-- The earliest match wins.
local SEPARATORS = { "%s+to%s*", "%s+in%s*", "%s*%->%s*", "%s*=>%s*", "%s*=%s*" }

-- A currency code is three to five letters, or one of the symbols.
local function currency(token)
    return SYMBOLS[token] or (token:match("^%a%a%a%a?%a?$") and token:lower())
end

-- Every separator position, earliest first, until the tail reads as a currency. `in` also matches
-- inside `inr`, so stopping at the first match would split `100 inr to usd` into `100` and
-- `r to usd`. An empty tail passes because a trailing separator names no target and falls through to the default.
---@return string|nil source, string|nil target
local function split(text)
    for at = 1, #text do
        for _, separator in ipairs(SEPARATORS) do
            local from, to = text:find("^" .. separator, at)
            local target = from and text:sub(to + 1)
            if target and (target == "" or currency(target)) then
                return text:sub(1, from - 1), target
            end
        end
    end
end

-- Accepts "50 usd", "$50", "50$", a bare "$", and a bare "usd" when `allow_implicit_amount` says
-- so. That needs a separator before it, or no application answering the query. The caller needs both values.
---@return number|nil amount, string|nil code
local function parse_source(text, allow_implicit_amount)
    text = util.trim(text)
    local amount, token = text:match("^([%d%.]+)%s*(.+)$")
    if amount then
        return tonumber(amount), currency(token)
    end
    -- A sign leads its amount, or stands alone for one unit.
    local sign, rest = text:match("^([^%w%s%.]+)%s*([%d%.]*)$")
    if SYMBOLS[sign] then
        return rest == "" and 1 or tonumber(rest), SYMBOLS[sign]
    end
    if allow_implicit_amount then
        return 1, currency(text)
    end
end

-- Unicode regional indicators start 127397 code points after ASCII letters.
local function mark(code)
    if MARKS[code] then return MARKS[code] end
    local country = FLAGS[code] or code:sub(1, 2)
    if not country:match("^%a%a$") then
        return country:upper()
    end
    local first, second = country:upper():byte(1, 2)
    return utf8.char(0x1F1E6 + first - 65, 0x1F1E6 + second - 65)
end

local function rate_text(at, today)
    if not at or at == 0 then
        return ""
    end
    local same_day = os.date("%Y%j", at) == os.date("%Y%j", today)
    return ", rate from " .. (same_day and "today" or (os.date("%d %b", at):gsub("^0", "")))
end

local function worth(amount)
    if amount ~= 0 and math.abs(amount) < 1 then
        return string.format("%.4g", amount)
    end
    return util.thousands(string.format("%.2f", amount))
end

-- One request in flight. A reload kills a live one, and its callback clears this guard.
local requesting = state("currency_fetching", false)
-- A failure leaves `currency_updated_at` stale, so without a deadline the tick would curl every
-- second for as long as the endpoint is down. `nil` is a reload's kill or a failed spawn: retry soon.
local next_attempt = state("currency_next_attempt", 0)
local RETRY_SECONDS = 3600
local KILLED_RETRY_SECONDS = 5

local function fetch()
    if requesting:get() then
        return
    end
    requesting:set(true)
    util.fetch_json(URL, function(data, code)
        requesting:set(false)
        local rates = data and data.usd
        if type(rates) ~= "table" then
            local wait = code and RETRY_SECONDS or KILLED_RETRY_SECONDS
            log.warn(("currency: fetch failed (curl exited %s), retrying in %ds"):format(tostring(code), wait))
            next_attempt:set(mantle.clock:now() + wait)
            return
        end
        -- `data.usd["usd"] = 1.0`: the base is absent from its own table.
        rates.usd = 1.0
        store:set("currency_rates", rates)
        store:set("currency_updated_at", os.time())
    end)
end

-- Wait for storage: `currency_updated_at` reads its `0` default first, and fetching on that spends
-- a request the stored rates were about to answer. A level test, not a first-push edge, which a
-- reload would install too late to ever see.
mantle.clock:on_change(function(system)
    if not system or mantle.storage:get() == nil then
        return
    end
    -- Two clocks: the retry is this session's duration, freshness a wall-clock stamp on disk.
    if system.monotonic < next_attempt:get() then
        return
    end
    if system.time - store.currency_updated_at:get() >= REFRESH_SECONDS then
        fetch()
    end
end)

-- `allow_bare` lets a code with no amount and no separator claim the row.
---@return Answer|nil
function M.claims(query, rates, updated_at, allow_bare, today)
    -- A comma left over is a decimal elsewhere, so `1,50` goes to a web search.
    local text = util.ungroup((util.trim(query):lower():gsub("%s+", " ")))
    for _, name in ipairs(NAMES) do
        text = text:gsub("%f[%a]" .. name[1] .. "%f[%A]", name[2])
    end
    -- "100 usd eur" names both without a word between.
    text = text:gsub("^([%d%.]+ ?%a%a%a) (%a%a%a)$", "%1 to %2")
    local source, target = split(text)
    local amount, from = parse_source(source or text, source ~= nil or allow_bare)
    if not (amount and from) then
        return nil
    end
    local to = (target or "") == "" and (from == "egp" and "usd" or "egp") or currency(target or "")
    if not to or from == to then
        return nil
    end
    local function convert(code)
        local from_rate, to_rate = tonumber(rates[from]), tonumber(rates[code])
        if not from_rate or not to_rate or from_rate <= 0 or to_rate <= 0 then
            return nil
        end
        local converted = (amount / from_rate) * to_rate
        if converted ~= converted or converted == math.huge then
            return nil
        end
        local result = worth(converted)
        return { mark = mark(code), name = result .. " " .. code:upper(), note = TITLES[code], payload = result }
    end
    local answer = convert(to)
    if answer then
        answer.note = string.format("%.14g %s%s", amount, from:upper(), rate_text(updated_at, today))
        answer.more = {}
        for _, code in ipairs(USUAL) do
            if code ~= from and code ~= to and #answer.more < 3 then
                answer.more[#answer.more + 1] = convert(code)
            end
        end
    end
    return answer
end

return M

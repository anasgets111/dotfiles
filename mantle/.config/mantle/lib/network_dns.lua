-- DNS on a saved NetworkManager profile: the picker's choices, what a profile's servers read as, and
-- the `update_profile` edit for a choice.
local util = require("lib.util")

local M = {}

M.CHOICES = { "Auto", "Google", "Cloudflare", "Custom" }

local PRESETS = {
    Google = { ipv4 = { "8.8.8.8", "8.8.4.4" }, ipv6 = { "2001:4860:4860::8888", "2001:4860:4860::8844" } },
    Cloudflare = { ipv4 = { "1.1.1.1", "1.0.0.1" }, ipv6 = { "2606:4700:4700::1111", "2606:4700:4700::1001" } },
}

-- The active profile of `kind`; Wi-Fi also matches `ssid`, since another radio may hold a profile.
function M.active_profile(state, kind, ssid)
    return util.find(state and state.profiles or {}, function(profile)
        return profile.active and profile.kind == kind and (ssid == nil or profile.ssid == ssid)
    end)
end

-- A family's static servers, a DNS-over-TLS one ("dns+tls://1.1.1.1#one.one.one.one") by its host.
local function servers(profile, family)
    local out = {}
    for _, server in ipairs(profile and profile[family] and profile[family].dns or {}) do
        out[#out + 1] = server:match("#(.+)$") or server:match("://(.+)$") or server
    end
    return out
end

function M.servers(profile)
    return util.concat(servers(profile, "ipv4"), servers(profile, "ipv6"))
end

-- One line for the card: the servers the device uses, else the saved ones until it reports. IPv4
-- first, as it is the shorter, else IPv6.
function M.summary(profile, live)
    local by_family = { {}, {} }
    for _, server in ipairs(live and #live > 0 and live or M.servers(profile)) do
        local family = by_family[server:find(":", 1, true) and 2 or 1]
        family[#family + 1] = server
    end
    local shown = #by_family[1] > 0 and by_family[1] or by_family[2]
    if #shown > 0 then
        return table.concat(shown, " · ")
    end
    return profile and profile.ipv4 and profile.ipv4.ignore_auto_dns and "None" or "From router"
end

-- A preset only when the IPv4 servers are exactly its own, so a mixed list reads as Custom.
function M.choice(profile)
    local saved = servers(profile, "ipv4")
    if #M.servers(profile) == 0 then
        return profile and profile.ipv4 and profile.ipv4.ignore_auto_dns and "Custom" or "Auto"
    end
    for name, preset in pairs(PRESETS) do
        if table.concat(preset.ipv4, " ") == table.concat(saved, " ") then
            return name
        end
    end
    return "Custom"
end

local function ipv4(text)
    local parts = { text:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$") }
    return #parts == 4 and not util.find(parts, function(part) return tonumber(part) > 255 end)
end

-- ponytail: a shape check, not a full IPv6 parser. NetworkManager rejects the rest into the
-- profile's `error`.
local function ipv6(text)
    return text:find(":", 1, true) ~= nil and text:match("^[%x:%.]+$") ~= nil
end

-- Typed servers split by family, or `nil` and the first word that is not an address.
function M.parse(text)
    local out = { ipv4 = {}, ipv6 = {} }
    for word in text:gmatch("[^%s,;]+") do
        local family = ipv4(word) and "ipv4" or ipv6(word) and "ipv6"
        if not family then
            return nil, word
        end
        out[family][#out[family] + 1] = word
    end
    if #out.ipv4 + #out.ipv6 == 0 then
        return nil, ""
    end
    return out
end

-- `update_profile`'s edit. A fixed choice ignores the router's servers on both families, so none
-- leak in beside it.
---@param lists? { ipv4: string[], ipv6: string[] } Custom's servers, from `parse`.
function M.edit(choice, lists)
    if choice == "Auto" then
        return { ipv4 = { dns = {}, ignore_auto_dns = false }, ipv6 = { dns = {}, ignore_auto_dns = false } }
    end
    local chosen = PRESETS[choice] or lists
    return {
        ipv4 = { dns = chosen.ipv4, ignore_auto_dns = true },
        ipv6 = { dns = chosen.ipv6, ignore_auto_dns = true },
    }
end

return M

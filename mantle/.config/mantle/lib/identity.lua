-- Who is logged in: GECOS from `getent passwd`, host from `uname -n`, read once per session.
-- Callers draw `$USER` and "localhost" until they answer. Named state so a reload spawns nothing.
local util = require("lib.util")

local identity = state("lock_identity", { name = "", host = "" })

local USER = os.getenv("USER") or "user"

local function remember(field, value)
    value = util.trim(value)
    -- Field at a time: the two processes finish in either order.
    if value ~= "" then
        identity:set(util.with(identity:get(), field, value))
    end
end

if identity:get().name == "" then
    -- Field five is GECOS; its first comma-separated part is the full name.
    process.capture("getent", { "passwd", USER }, function(out)
        remember("name", (out or ""):match("^[^:]*:[^:]*:[^:]*:[^:]*:([^,:]*)") or "")
    end)
end

if identity:get().host == "" then
    process.capture("uname", { "-n" }, function(out)
        remember("host", out or "")
    end)
end

local full_name = identity:map(function(who)
    return who.name ~= "" and who.name or USER
end)

return {
    full_name = full_name,
    account = identity:map(function(who)
        return string.format("%s@%s", USER, who.host ~= "" and who.host or "localhost")
    end),
    initials = full_name:map(util.initials),
}

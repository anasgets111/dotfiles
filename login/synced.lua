-- What the desktop shell last copied to `/var/lib/mantle-login`, handed over in the environment by
-- `system/start`. Someone else's data: anything missing or malformed falls back to what root installed.
local ok, found = pcall(json.decode, os.getenv("MANTLE_LOGIN_THEME") or "")
found = ok and type(found) == "table" and found or {}
local given = type(found.colours) == "table" and found.colours or {}

local function text(value, pattern)
    return type(value) == "string" and value:match(pattern) or nil
end

local picture = text(found.wallpaper, "^wallpaper%.%w+$")
return {
    colours = {
        preset = text(given.preset, "^%w+$"),
        accent = text(given.accent, "^%w+$"),
        dark = given.dark ~= false,
        seed = text(given.seed, "^#%x%x%x%x%x%x$"),
        variant = text(given.variant, "^[%w_]+$"),
        contrast = type(given.contrast) == "number" and given.contrast or nil,
    },
    wallpaper = picture and "/var/lib/mantle-login/" .. picture or mantle.config_dir .. "/wallpaper.svg",
    fit = text(found.fit, "^contain$") or text(found.fit, "^stretch$") or "cover",
    clock_24h = found.clock_24h == true,
}

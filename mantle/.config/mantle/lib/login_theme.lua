-- Keeps the login screen on the first screen's wallpaper and this shell's colours. It gets data, never
-- code. Root creates the folder where that login screen is set up; without it nothing is copied, and a new
-- one is filled at the next reload.
local store = require("lib.store")
local wallpaper = require("lib.wallpaper")

local FOLDER = "/var/lib/mantle-login"
-- The picture lands before the file that names it, and each through a rename, so a login never reads half.
local COPY = [[
[ -O "$1" ] || exit 0
new="$1/.new.$$"; trap 'rm -f -- "$new"' EXIT
cmp -s -- "$2" "$1/$3" || { cp -- "$2" "$new" && chmod 644 -- "$new" && mv -- "$new" "$1/$3"; } || exit 1
printf %s "$4" > "$new" && chmod 644 -- "$new" && mv -- "$new" "$1/theme.json" || exit 1
find "$1" -maxdepth 1 -name 'wallpaper.*' ! -name "$3" -delete
]]

-- A colour change rewrites this file, which reloads the shell and so runs `sync` again.
local found, colours = pcall(require, "config.wallpaper_colours")

local picture = computed({ mantle.folders, mantle.screens, store.wallpapers }, function(files, screens, wallpapers)
    local first = screens and screens[1]
    return first and {
        path = wallpaper.path_in(wallpapers, first.name, files),
        fit = wallpaper.fit_in(wallpapers, first.name),
    } or {}
end, {})

local last
local function sync()
    local now = picture:get()
    if mantle.storage:get() == nil or not now.path or not found then
        return
    end
    local name = "wallpaper." .. (now.path:match("%.(%w+)$") or "png"):lower()
    local text = json.encode({ colours = colours, wallpaper = name, fit = now.fit })
    if last == now.path .. text then
        return
    end
    last = now.path .. text
    process.run("sh", { "-c", COPY, "sh", FOLDER, now.path, name, text }, function(line)
        log.warn("login theme:", line)
    end, function() end)
end

picture:on_change(sync)
mantle.storage:on_change(sync)
sync()

-- The chosen player's cover: `path`, `""` until there is one, `expected` while a player names one, and
-- `glass`, the panel's glass in the cover's own hue.
--
-- `album_art_path` is local covers only; a remote one (Spotify's) arrives as `art_url`. Each player's
-- latest is downloaded into one file named for it and moved into place whole, so the image never
-- reads half a cover. A newer cover kills the download it replaces.
local theme = require("config.theme")
local util = require("lib.util")
local media = require("lib.media")

local ART_DIR = (os.getenv("XDG_CACHE_HOME") or ((os.getenv("HOME") or "") .. "/.cache")) .. "/mantle/art"
local FETCH = 'curl -fsSL --max-time 10 --create-dirs -o "$1.part" "$2" && mv "$1.part" "$1"'
local held = state("media_remote_art", {}) -- player id -> the `art_url` its file holds
local downloads = {}                       -- player id -> { url, handle } of its latest download, no `url` once it may be retried

mantle.mpris:on_change(function(mpris)
    for _, player in ipairs((mpris and mpris.players) or {}) do
        local id, url = player.id, player.art_url or ""
        local current = downloads[id]
        if url:match("^https?://") and not (current and current.url == url) then
            if current then
                current.handle:kill()
            end
            local path = ART_DIR .. "/" .. id
            local download = { url = url }
            downloads[id] = download
            download.handle = process.run("sh", { "-c", FETCH, "sh", path, url }, function() end, function(code)
                if code == 0 then
                    held:set(util.with(held:get(), id, url))
                elseif code ~= 22 then
                    -- Not the server's refusal: the next push tries again.
                    download.url = nil
                end
            end)
        end
    end
end)

local path = computed({ media.selected, held }, function(player, fetched)
    if not player then
        return ""
    end
    if player.album_art_path ~= "" then
        return player.album_art_path
    end
    -- Only this track's cover, never the last one while the new one downloads.
    return player.art_url and fetched[player.id] == player.art_url and ART_DIR .. "/" .. player.id or ""
end, "")

-- Only in the dark: over a light ground the hue turns milky.
local glass = state("media_glass", theme.GLASS)
local reading
local function tint(cover)
    if reading then reading:cancel() end
    reading = nil
    if cover == "" or not theme.dark then
        glass:set(theme.GLASS)
        return
    end
    reading = palette.quantize(cover, nil, function(found)
        local cast = found and found[1] and palette.hct(found[1].color)
        glass:set(cast and theme.with_opacity(palette.from_hct {
            hue = cast.hue, chroma = math.min(cast.chroma, 22), tone = palette.hct(theme.BG).tone,
        }, theme.opacity.glass) or theme.GLASS)
    end)
end
path:on_change(tint)
tint(path:get() or "")

return {
    path = path,
    expected = media.selected:map(function(player)
        return player ~= false and (player.album_art_path ~= "" or player.art_url ~= "")
    end),
    glass = glass,
}

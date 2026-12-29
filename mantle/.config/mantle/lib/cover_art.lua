-- The chosen player's cover: `path`, `""` until there is one, `expected` while one is
-- there or on its way, and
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
local held = state("media_remote_art", {})   -- player id -> the `art_url` its file holds
local failed = state("media_failed_art", {}) -- player id -> the art, by `art_of`, that would not download or draw
local downloads = {}                         -- player id -> { url, handle } of its latest download, no `url` once it may be retried

local function art_of(player)
    return player.album_art_path .. "\0" .. (player.art_url or "")
end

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
                -- `nil` is a kill: a newer cover took its place.
                if code ~= nil then
                    failed:set(util.with(failed:get(), id, code ~= 0 and art_of(player) or nil))
                end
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

local path = computed({ media.selected, held, failed }, function(player, fetched, bad)
    if not player or bad[player.id] == art_of(player) then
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
    local player = media.selected:get()
    if cover == "" or not player then
        glass:set(theme.GLASS)
        return
    end
    reading = palette.quantize(cover, nil, function(found)
        if not found then
            failed:set(util.with(failed:get(), player.id, art_of(player)))
        end
        local cast = theme.dark and found and found[1] and palette.hct(found[1].color)
        glass:set(cast and theme.with_opacity(palette.from_hct {
            hue = cast.hue, chroma = math.min(cast.chroma, 22), tone = palette.hct(theme.BG).tone,
        }, theme.opacity.glass) or theme.GLASS)
    end)
end
path:on_change(tint)
tint(path:get() or "")

return {
    path = path,
    -- A `file://` address counts only through `album_art_path`, since a phone's player may send one with no path.
    expected = computed({ media.selected, path, failed }, function(player, cover, bad)
        return cover ~= "" or player ~= false and bad[player.id] ~= art_of(player)
            and (player.art_url or ""):match("^https?://.") ~= nil
    end, false),
    glass = glass,
}

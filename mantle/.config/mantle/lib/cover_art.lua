-- The chosen player's cover as an image path, `""` until there is one.
--
-- `album_art_path` is local covers only; a remote one (Spotify's) arrives as `art_url`. Each player's
-- latest is downloaded into one file named for it and moved into place whole, so the image never
-- reads half a cover. A newer cover kills the download it replaces.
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

return computed({ media.selected, held }, function(player, fetched)
    if not player then
        return ""
    end
    if player.album_art_path ~= "" then
        return player.album_art_path
    end
    -- Only this track's cover, never the last one while the new one downloads.
    return player.art_url and fetched[player.id] == player.art_url and ART_DIR .. "/" .. player.id or ""
end)

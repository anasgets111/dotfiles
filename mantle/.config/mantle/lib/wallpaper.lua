-- File and fit per output, stored as one `{ path, fit }` table per output under `wallpapers`, plus `all` for a
-- display without its own.
-- `modules/global/wallpaper.lua` draws it and the launcher picks it. The `mantle.folders` watches start during
-- evaluation, so the launcher and the bar's right-click have their listings before they open.
local store = require("lib.store")
local util = require("lib.util")
local theme = require("config.theme")
local icons = require("config.icons")
local actions = require("lib.actions")

local wallpaper = {}

wallpaper.FOLDER = "/mnt/Work/1Wallpapers/Main"
-- `image.fit` values the picker offers; the engine also has `tile`, and no `center`.
wallpaper.FITS = { "cover", "contain", "stretch" }
-- The engine supplies cross-dissolve and fragment-shader support but knows nothing of this folder.
wallpaper.SHADER_FOLDER = mantle.config_dir .. "/shaders"
-- Only `wallpaper_<name>.frag` is a transition; the folder also holds the launcher's shader.
local SHADER_PREFIX = "wallpaper_"
local NO_SHADER = "fade"

local function random_center()
    return { center_x = math.random(), center_y = math.random(), softness = 0.1 }
end

-- Shaders without a row run with zero-valued uniforms.
local RANDOM_PARAMS = {
    wipe = function()
        return { direction = math.floor(math.random() * 4), softness = 0.1 }
    end,
    disc = random_center,
    portal = random_center,
    stripes = function()
        return { count = math.random(4, 24), angle = math.random() * 360, softness = 0.1 }
    end,
    pixelate = function()
        return { softness = 0.35 }
    end,
}

-- Built-in transition first, followed by discovered wallpaper shaders.
wallpaper.effects = mantle.folders:map(function(files)
    local names = { NO_SHADER }
    ---@type Folder?
    local folder = files.watched[wallpaper.SHADER_FOLDER]
    for _, entry in ipairs(folder and folder.entries or {}) do
        names[#names + 1] = entry.name:match("^" .. SHADER_PREFIX .. "(.+)%.frag$")
    end
    return names
end, { NO_SHADER })

-- The stored effect if the folder still holds it, else the built-in.
wallpaper.effect = computed({ store.wallpaper_transition, wallpaper.effects }, function(stored, names)
    return util.find(names, function(name) return name == stored end) or NO_SHADER
end)

-- The picture tried on the desktop, or `""`. Only `path_of` reads it: the colours and the login screen follow
-- what is stored.
wallpaper.preview = state("wallpaper_preview", "")
-- Browsing plays the chosen effect too, since keeping a picture changes nothing on the desktop; only shorter, so
-- the next picture need not wait. A plain fade, with nothing to watch, is as quick as any opening.
local TRY_MS = 700
local TRY_FADE_MS = theme.motion.open.duration
local trying = pulse(wallpaper.preview, TRY_MS)

---The `transition` table for every `image` of the wallpaper: one signal, so the picker's copy of the desktop runs
---in step with the desktop. It depends on the pictures too, so every change draws fresh parameters; a run under
---way keeps the spec the engine copied.
wallpaper.transition = computed({ wallpaper.effect, trying, wallpaper.preview, store.wallpapers },
    function(effect, quick)
        if effect == NO_SHADER then
            return { duration = quick and TRY_FADE_MS or 1500, easing = "in_out_sine" }
        end
        local params = RANDOM_PARAMS[effect]
        return {
            -- Not `in_out_cubic`: 99.6% done at t=0.9, so its last 150ms stalls.
            duration = quick and TRY_MS or 1500,
            easing = "in_out_sine",
            shader = wallpaper.SHADER_FOLDER .. "/" .. SHADER_PREFIX .. effect .. ".frag",
            params = params and params() or nil,
        }
    end)

-- The screen a pick goes to, or every one; no connector is called "all". An unplugged choice reads as all but is
-- kept, so a replugged screen gets it back.
wallpaper.ALL = "all"
local monitor = state("wallpaper_monitor", wallpaper.ALL)
wallpaper.monitor = computed({ monitor, mantle.screens }, function(chosen, screens)
    return util.find(screens, function(screen) return screen.name == chosen end) and chosen or wallpaper.ALL
end)
function wallpaper.set_monitor(name)
    monitor:set(name)
end

-- What the folder reads as until its first listing.
local UNLISTED = { ready = false, entries = {} }

---@param files FoldersState|nil
---@return Folder
local function folder_in(files)
    return files and files.watched[wallpaper.FOLDER] or UNLISTED
end

-- The picker's folder, live.
wallpaper.folder = mantle.folders:map(folder_in, UNLISTED)

-- ponytail: a deleted file draws only the ground; the VM has no `io`, so only `FOLDER` is checked.
local function missing_in(files, path)
    local folder = folder_in(files)
    if not folder.ready or path:match("^(.*)/") ~= wallpaper.FOLDER then
        return false
    end
    return util.find(folder.entries, function(entry) return entry.path == path end) == nil
end

---Path for `output` from one stored `wallpapers` table. Pure for one `computed` over every screen.
---@param wallpapers table
---@param output string
---@param files FoldersState|nil
---@return string
function wallpaper.path_in(wallpapers, output, files)
    local stored = (wallpapers[output] or wallpapers.all or {}).path
    if type(stored) == "string" and stored ~= "" and not missing_in(files, stored) then
        return stored
    end
    -- Shipped beside `shell.lua`.
    return mantle.config_dir .. "/wallpaper.svg"
end

function wallpaper.fit_in(wallpapers, output)
    local stored = (wallpapers[output] or wallpapers.all or {}).fit
    return util.find(wallpaper.FITS, function(fit) return fit == stored end) or "cover"
end

local function shown_in(output, wallpapers, files, preview, chosen)
    if preview ~= "" and (chosen == wallpaper.ALL or chosen == output) then
        return preview
    end
    return wallpaper.path_in(wallpapers, output, files)
end
local SHOWN = { store.wallpapers, mantle.folders, wallpaper.preview, wallpaper.monitor }

function wallpaper.path_of(output)
    return computed(SHOWN, function(...) return shown_in(output, ...) end, "")
end

function wallpaper.fit_of(output)
    return store.wallpapers:map(function(wallpapers)
        return wallpaper.fit_in(wallpapers, output)
    end)
end

-- The same two for the screen being worked on.
local focused = mantle.workspaces:map(util.focused_output, "")
wallpaper.focused_path = computed({ focused, table.unpack(SHOWN) }, shown_in, "")
wallpaper.focused_fit = computed({ store.wallpapers, focused }, wallpaper.fit_in, "cover")

-- `{ path, fit }` on the first screen, whose picture sets the colours and the login screen; empty without one.
wallpaper.first = computed({ mantle.folders, mantle.screens, store.wallpapers }, function(files, screens, wallpapers)
    local first = screens[1]
    return first and {
        path = wallpaper.path_in(wallpapers, first.name, files),
        fit = wallpaper.fit_in(wallpapers, first.name),
    } or {}
end, {})

---Set all outputs in one write: the stored signal updates only on the next push.
local function write(outputs, key, value, read)
    local stored = store.wallpapers:get()
    local next_value = stored
    for _, output in ipairs(outputs) do
        local selected = type(value) == "function" and value() or value
        if read(stored, output) ~= selected then
            next_value = util.with(next_value, output, util.with(next_value[output] or next_value.all, key, selected))
        end
    end
    -- Every display was set, so one plugged in later takes the same. No connector is called "all".
    if #outputs == #mantle.screens:get() then
        next_value = util.with(next_value, "all", next_value[outputs[1]] or next_value.all)
    end
    if next_value ~= stored then
        store:set("wallpapers", next_value)
    end
end

function wallpaper.set(outputs, path)
    if path == "" or missing_in(mantle.folders:get(), path) then
        return
    end
    write(outputs, "path", path, wallpaper.path_in)
end

function wallpaper.set_fit(outputs, fit)
    write(outputs, "fit", fit, wallpaper.fit_in)
end

-- `read`'s answer for the chosen screens, or `""` where they disagree, so no tick picks between two answers.
local function chosen_screens(read)
    return computed({ store.wallpapers, mantle.screens, wallpaper.monitor }, function(wallpapers, screens, chosen)
        local first
        for _, screen in ipairs(screens) do
            if chosen == wallpaper.ALL or chosen == screen.name then
                local value = read(wallpapers, screen.name)
                if first ~= nil and value ~= first then
                    return ""
                end
                first = value
            end
        end
        return first or ""
    end)
end
wallpaper.current = chosen_screens(wallpaper.path_in)
wallpaper.current_fit = chosen_screens(wallpaper.fit_in)

function wallpaper.targets()
    local chosen = wallpaper.monitor:get()
    return chosen == wallpaper.ALL and wallpaper.outputs() or { chosen }
end

---Connector names of every screen.
---@return string[]
function wallpaper.outputs()
    return util.map(mantle.screens:get(), function(screen) return screen.name end)
end

---One folder draw per screen. No-op before the listing lands or when it is empty.
function wallpaper.randomize_all()
    local entries = wallpaper.folder:get().entries
    if #entries == 0 then
        return
    end
    write(wallpaper.outputs(), "path", function()
        return entries[math.random(#entries)].path
    end, wallpaper.path_in)
end

-- `gif` animates (ADR-0233); one too long for the engine's frame budget draws as a still.
mantle.folders:watch(wallpaper.FOLDER, { "jpg", "jpeg", "png", "webp", "gif" })
mantle.folders:watch(wallpaper.SHADER_FOLDER, { "frag" })

actions.add {
    id = "random-wallpaper",
    name = "Random wallpaper",
    icon = icons.shuffle,
    group = "Look",
    at = 1,
    words = "shuffle, background, picture",
    run = function()
        local before = store.wallpapers:get()
        wallpaper.randomize_all()
        return "A new wallpaper is on your desktop", { wallpapers = before }
    end,
}

return wallpaper

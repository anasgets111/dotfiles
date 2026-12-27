-- File and fit per output, stored as one `{ path, fit }` table per output under `wallpapers`, plus `all` for a
-- display without its own.
-- Drawing and picking live in `modules/global/wallpaper{,_picker}.lua`. The `mantle.folders` watches
-- start during evaluation, so the picker and the bar's right-click have their listings before they open.
local store = require("lib.store")
local util = require("lib.util")

local wallpaper = {}

wallpaper.FOLDER = "/mnt/Work/1Wallpapers/Main"
-- `image.fit` values the picker offers; the engine also has `tile`, and no `center`.
wallpaper.FITS = {
    { value = "cover",   label = "Fill" },
    { value = "contain", label = "Fit" },
    { value = "stretch", label = "Stretch" },
}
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

function wallpaper.set_effect(name)
    if type(name) == "string" and name ~= "" and store.wallpaper_transition:get() ~= name then
        store:set("wallpaper_transition", name)
    end
end

---The `transition` table for the wallpaper `image`. It depends on the stored wallpapers too, so
---every change draws fresh parameters; a run under way keeps the spec the engine copied.
function wallpaper.transition()
    return computed({ wallpaper.effect, store.wallpapers }, function(effect)
        -- Not `in_out_cubic`: 99.6% done at t=0.9, so its last 150ms stalls.
        local spec = { duration = 1500, easing = "in_out_sine" }
        if effect ~= NO_SHADER then
            local params = RANDOM_PARAMS[effect]
            spec.shader = wallpaper.SHADER_FOLDER .. "/" .. SHADER_PREFIX .. effect .. ".frag"
            spec.params = params and params() or nil
        end
        return spec
    end)
end

local function is_fit(value)
    return util.find(wallpaper.FITS, function(fit) return fit.value == value end) ~= nil
end

-- ponytail: a deleted file draws only the ground; the VM has no `io`, so only `FOLDER` is checked.
local function missing_in(files, path)
    local folder = wallpaper.folder_in(files)
    if not folder or not folder.ready or path:match("^(.*)/") ~= wallpaper.FOLDER then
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
    local fit = (wallpapers[output] or wallpapers.all or {}).fit
    return is_fit(fit) and fit or "cover"
end

function wallpaper.path_of(output)
    return computed({ store.wallpapers, mantle.folders }, function(wallpapers, files)
        return wallpaper.path_in(wallpapers, output, files)
    end, "")
end

function wallpaper.fit_of(output)
    return store.wallpapers:map(function(wallpapers)
        return wallpaper.fit_in(wallpapers, output)
    end)
end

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
    if not is_fit(fit) then
        return
    end
    write(outputs, "fit", fit, wallpaper.fit_in)
end

---Watched folder from the last `mantle.folders` push, or `nil` before the first.
---@param files FoldersState|nil
---@return Folder|nil
function wallpaper.folder_in(files)
    return files and files.watched and files.watched[wallpaper.FOLDER] or nil
end

---Connector names of every screen, now or in the given list.
---@param screens? Screen[]
---@return string[]
function wallpaper.outputs(screens)
    local names = {}
    for _, screen in ipairs(screens or mantle.screens:get()) do
        names[#names + 1] = screen.name
    end
    return names
end

---One folder draw per screen. No-op before the listing lands or when it is empty.
function wallpaper.randomize_all()
    local folder = wallpaper.folder_in(mantle.folders:get())
    local entries = folder and folder.entries or {}
    if #entries == 0 then
        return
    end
    write(wallpaper.outputs(), "path", function()
        return entries[math.random(#entries)].path
    end, wallpaper.path_in)
end

-- `mantle call wallpaper.set [PATH]` sets PATH on every screen, or a random wallpaper per screen.
action("wallpaper.set", function(path)
    if not path then
        return wallpaper.randomize_all()
    end
    wallpaper.set(wallpaper.outputs(), path)
end)

-- `gif` animates (ADR-0233); one too long for the engine's frame budget draws as a still.
mantle.folders:watch(wallpaper.FOLDER, { "jpg", "jpeg", "png", "webp", "gif" })
mantle.folders:watch(wallpaper.SHADER_FOLDER, { "frag" })

return wallpaper

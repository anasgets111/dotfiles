-- Which colours are in use. The first screen's wallpaper, quantized and scored, gives one seed, or
-- `store.colour_source` names a preset; `store.colour_scheme` picks dark or light. Each new choice goes to
-- `lib/app_colours.lua`, which writes it into the shell and the apps.
local store = require("lib.store")
local wallpaper = require("lib.wallpaper")
local util = require("lib.util")
local icons = require("config.icons")
local actions = require("lib.actions")
local presets = require("config.colour_presets")
local write_apps = require("lib.app_colours")

local colour_choice = {
    -- Up to four seeds Score found in the first screen's wallpaper, best first, or the preset's accents,
    -- up to eight; the picker's swatches.
    candidates = state("colour_candidates", {}),
    -- The seed in use: a chosen candidate, else the best.
    seed = state("colour_seed", ""),
    -- The first screen's wallpaper's own seeds, whatever the source, for the Settings tile that offers them.
    from_wallpaper = state("colour_from_wallpaper", {}),
}

-- Catppuccin mauve, for a wallpaper that cannot be quantized (the shipped SVG).
local FALLBACK_SEED = "#CBA6F7"
-- A preset's accents, in swatch order.
local PRESET_ACCENTS = { "mauve", "blue", "teal", "green", "yellow", "peach", "red", "pink" }

-- The colour source, its preset if it is one, and that preset's flavour for the current mode.
local function current_source()
    local source = store.colour_source:get()
    local preset = presets[source]
    return source, preset, preset and preset[store.colour_scheme:get() == "light" and "light" or "dark"]
end

-- One run at a time; completion rechecks inputs unless the shell-file write reloads the shell.
local running, last, quantizing = false, nil, nil
-- The wallpaper `from_wallpaper` was read from.
local seeds_path = state("colour_wallpaper_path", "")
local sync

local function use(candidates, seed, choice, compositor)
    colour_choice.candidates:set(candidates)
    colour_choice.seed:set(seed)
    write_apps(choice, compositor, function()
        running = false
        sync()
    end)
    -- After the call, whose `done` always comes later: a malformed stored style raises in it, and must not
    -- block the next run.
    running = true
end

-- `path`'s seeds, best first. A newer call drops an older one still under way.
local function read_seeds(path, done)
    local function found_seeds(seeds)
        seeds_path:set(path)
        colour_choice.from_wallpaper:set(seeds)
        done(seeds)
    end
    if path:match("%.svg$") then
        return found_seeds({ FALLBACK_SEED })
    end
    quantizing = palette.quantize(path, { depth = 7 }, function(found)
        if not found or not found[1] then
            return found_seeds({ FALLBACK_SEED })
        end
        local seeds = palette.score(found)
        -- Score's stand-in when no swatch is chromatic; a grey wallpaper keeps its own commonest grey.
        if seeds[1] == "#4285F4" and not util.find(found, function(swatch) return swatch.color:upper() == "#4285F4" end) then
            seeds = { found[1].color }
        end
        found_seeds(seeds)
    end)
end

function sync()
    if running then
        return
    end
    local path, workspaces = wallpaper.first:get().path, mantle.workspaces:get()
    if mantle.storage:get() == nil or not path then
        return
    end
    local dark, variant = store.colour_scheme:get() ~= "light", store.colour_style:get()
    local contrast = store.colour_contrast:get()
    local source, preset, flavour = current_source()
    local chosen = store[preset and "colour_preset_accents" or "colour_accents"]:get()[preset and source or path]
    -- The compositor is part of the key: its border file waits until `workspaces` names it.
    local compositor = workspaces and workspaces.compositor
    -- A preset ignores the style and contrast, so changing them there is no new key.
    local key = table.concat({ source, path, tostring(dark), preset and "" or variant .. contrast, tostring(chosen),
        tostring(compositor) }, "|")
    if last == key then
        return
    end
    last = key
    if quantizing then
        quantizing:cancel()
    end
    if preset then
        local accent = flavour[chosen] and chosen or preset.default_accent
        -- A colour repeated across slots is one swatch.
        local candidates = {}
        for _, name in ipairs(PRESET_ACCENTS) do
            if not util.find(candidates, function(hex) return hex == flavour[name] end) then
                candidates[#candidates + 1] = flavour[name]
            end
        end
        if seeds_path:get() ~= path then read_seeds(path, function() end) end
        return use(candidates, flavour[accent], { preset = source, accent = accent, dark = dark }, compositor)
    end
    read_seeds(path, function(candidates)
        local seed = chosen or candidates[1]
        -- A grey seed under any other variant takes an arbitrary hue at full chroma.
        local style = palette.hct(seed).chroma < 5 and "monochrome" or variant
        use(candidates, seed, { seed = seed, dark = dark, variant = style, contrast = contrast }, compositor)
    end)
end

local storage_ready = mantle.storage:map(function()
    return true
end, false)
local compositor_name = mantle.workspaces:map(function(workspaces)
    return workspaces.compositor
end)
local wallpaper_path = wallpaper.first:map(function(first) return first.path or "" end)

for _, signal in ipairs({ storage_ready, store.colour_source, store.colour_style, store.colour_contrast,
    store.colour_scheme, store.colour_accents, store.colour_preset_accents, wallpaper_path, compositor_name }) do
    signal:on_change(sync)
end
sync()

-- `mantle call colours.mode` flips dark and light.
action("colours.mode", function()
    store:set("colour_scheme", store.colour_scheme:get() == "light" and "dark" or "light")
end)

---Keeps `seed` as the accent: by name for the preset in use, else for the first screen's wallpaper.
---The next run picks it up.
---@param seed string
function colour_choice.set_accent(seed)
    local source, preset, flavour = current_source()
    local path = wallpaper.first:get().path
    if preset then
        local name = util.find(PRESET_ACCENTS, function(accent) return flavour[accent] == seed end)
        if name then
            store:set("colour_preset_accents", util.with(store.colour_preset_accents:get(), source, name))
        end
    elseif path then
        store:set("colour_accents", util.with(store.colour_accents:get(), path, seed))
    end
end

actions.add {
    id = "accent",
    name = "Change accent",
    icon = icons.palette,
    group = "Look",
    at = 2,
    words = "accent colour, theme accent",
    swatch = colour_choice.seed:map(function(seed) return seed ~= "" and seed or "#00000000" end),
    run = function()
        colour_choice.set_accent(util.following(colour_choice.candidates:get(), colour_choice.seed:get()))
        return "Accent changed"
    end,
}

return colour_choice

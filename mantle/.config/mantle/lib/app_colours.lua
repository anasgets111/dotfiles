-- Writes one colour choice (`lib/colour_choice.lua`): `config/wallpaper_colours.lua` first, whose write reloads
-- the shell in its new colours, then the apps, from the run the reloaded shell starts for the same choice: its
-- roles fill `templates/`. Dark or light goes to the portal, so every toolkit follows it. Nothing
-- running flashes: GTK3 and Qt switch to a second copy of the colours instead of passing through a
-- stand-in theme or scheme.
local theme = require("config.theme")

local HOME = os.getenv("HOME") or ""
local TEMPLATES = mantle.config_dir .. "/templates/"
local INTERFACE = "org.gnome.desktop.interface"
local QT6CT = "~/.config/qt6ct/qt6ct.conf"
local SCHEMES = HOME .. "/.local/share/color-schemes/"
-- `out` gets the rendered template; `reload` is detached when its bytes changed, so the shell
-- reload this run ends in cannot kill it. `gtk4` asks for libadwaita's refresh. `compositor` writes
-- only under that compositor, so the other's config directory is never created; both reload
-- included files themselves. `encode` gets the text, the other mode's text and `dark`, and returns
-- what to write. GTK3 and Qt have their own writers below.
local TARGETS = {
    { template = "gtk4.css",         out = "~/.config/gtk-4.0/gtk.css",                   gtk4 = true },
    { template = "gtk4-colours.css", out = "~/.config/gtk-4.0/mantle-colours.css",        gtk4 = true },
    { template = "kitty.conf",       out = "~/.config/kitty/mantle-colours.conf",         reload = { "pkill", { "-USR1", "-x", "kitty" } } },
    -- SIGUSR2 makes btop re-read its config, theme included; its `color_theme` names `mantle`.
    { template = "btop.theme",       out = "~/.config/btop/themes/mantle.theme",          reload = { "pkill", { "-USR2", "-x", "btop" } } },
    { template = "hypr.lua",         out = "~/.config/hypr/config/wallpaper_colours.lua", compositor = "hyprland" },
    { template = "niri.kdl",         out = "~/.config/niri/wallpaper-colours.kdl",        compositor = "niri" },
    -- GtkSourceView never rescans its schemes, so a running GNOME Text Editor keeps the old one.
    {
        template = "sourceview.xml",
        out = "~/.local/share/gtksourceview-5/styles/mantle.xml",
        reload = { "gsettings", { "set", "org.gnome.TextEditor", "style-scheme", "mantle" } },
    },
    { template = "vesktop.css", out = "~/.config/vesktop/themes/mantle.css" },
    -- Zed reloads its themes directory live; its settings name `Mantle` for both modes.
    { template = "zed.json",    out = "~/.config/zed/themes/mantle.json" },
    -- T3 Code takes both modes in one file.
    {
        template = "t3code.json",
        out = "~/.t3/userdata/themes/mantle.json",
        encode = function(text, other, dark)
            return json.encode { version = 1, name = "Mantle", appearance = dark and "dark" or "light",
                colors = json.decode(text), variants = { [dark and "light" or "dark"] = json.decode(other) } }
        end,
    },
    -- Starship re-reads at the next prompt. Interactive fish re-chooses the theme on SIGURG
    -- (`conf.d/mantle_theme.fish`); every other fish ignores it.
    { template = "starship.toml", out = "~/.config/starship.toml" },
    { template = "fish.theme",    out = "~/.config/fish/themes/mantle.theme", reload = { "pkill", { "-URG", "-x", "fish" } } },
    -- Every Neovim already on `mantle` re-sources it.
    {
        template = "nvim.lua",
        out = "~/.local/share/nvim/site/colors/mantle.lua",
        reload = { "sh", { "-c", [[
for server in "$XDG_RUNTIME_DIR"/nvim.*; do
nvim --server "$server" --remote-expr "execute(get(g:, 'colors_name', '') == 'mantle' ? 'colorscheme mantle' : '')"
done >/dev/null 2>&1]] } }
    },
}
-- GTK4 re-parses `gtk.css` with its imports when a portal preference changes. Reduced motion is the
-- one whose 50 ms flip shows nothing; detached, so a shell reload cannot strand the user's value.
local LIBADWAITA_REFRESH = [[k="org.gnome.desktop.a11y.interface reduced-motion"; v=$(gsettings get $k)
gsettings set $k "$([ "$v" = "'reduce'" ] && echo no-preference || echo reduce)"; sleep 0.05; gsettings set $k "$v"]]

-- `{{role}}` is `#RRGGBB`, `{{role.rgb}}` is `r, g, b` (KDE), `{{role.bare}}` is `RRGGBB` (Hyprland).
-- A role that is not a colour is inserted as is.
local function render(template, roles)
    return (template:gsub("{{%s*([%w_]+)%.?(%w*)%s*}}", function(role, format)
        local hex = roles[role]
        if not hex or hex:sub(1, 1) ~= "#" then
            return hex
        end
        if format == "rgb" then
            return string.format("%d, %d, %d", tonumber(hex:sub(2, 3), 16), tonumber(hex:sub(4, 5), 16),
                tonumber(hex:sub(6, 7), 16))
        end
        return format == "bare" and hex:sub(2) or hex
    end))
end

-- Writes only a changed value: every write makes Electron apps redraw.
local function gsettings(schema, key, value, after)
    process.capture("gsettings", { "get", schema, key }, function(current)
        if current and current:match("^'(.*)'") == value then
            return after()
        end
        process.capture("gsettings", { "set", schema, key, value }, after)
    end)
end

-- Writes `{ path, text }` pairs in order, then `done(true)`; a failed write stops with `done(false)`,
-- so nothing is pointed at a half-written copy.
local function write_files(files, done, index)
    index = index or 1
    if not files[index] then
        return done(true)
    end
    file.write(files[index][1], files[index][2], nil, function(_, write_error)
        if write_error then
            log.warn("app colours:", write_error)
            return done(false)
        end
        write_files(files, done, index + 1)
    end)
end

-- An app holding `Mantle-A` reloads only when pointed at `Mantle-B`, and back. `in_use` names the copy
-- in use; when `path_of(that copy)` already holds `text` it stays, else `write(other, done)` fills the
-- other. `done(name)` gets the copy to point at, or nothing after a failed write.
local function alternate(in_use, path_of, text, write, done)
    local current = in_use and in_use:match("Mantle%-[AB]")
    local other = current == "Mantle-A" and "Mantle-B" or "Mantle-A"
    local function switch(old)
        if old == text then
            return done(current)
        end
        write(other, function(ok) done(ok and other or nil) end)
    end
    if current then
        file.read(path_of(current), switch)
    else
        switch()
    end
end

-- GTK3 re-reads a theme only when its name changes. Each copy imports adw-gtk3 and replaces its named
-- colours, libadwaita's from `colours` as `@define-color`; dark mode reads `gtk-dark.css`, and GTK4
-- apps without libadwaita the `gtk-4.0` files.
local function write_gtk_theme(template, colours, roles, done)
    local themes = HOME .. "/.local/share/themes/"
    local defines = {}
    for name, value in render(colours, roles):gmatch("%-%-([%w-]+): ([^;]+);") do
        defines[#defines + 1] = string.format("@define-color %s %s;", (name:gsub("-", "_")), value)
    end
    roles.adw_colours = table.concat(defines, "\n")
    roles.gtk = "gtk-3.0"
    local gtk3 = render(template, roles)
    roles.gtk = "gtk-4.0"
    local gtk4 = render(template, roles)
    process.capture("gsettings", { "get", INTERFACE, "gtk-theme" }, function(in_use)
        alternate(in_use, function(name) return themes .. name .. "/gtk-3.0/gtk.css" end, gtk3, function(name, written)
            local dir = themes .. name
            -- `gtk-3.0/gtk.css` last: it is the file a later run compares.
            write_files({
                { dir .. "/gtk-3.0/gtk-dark.css", gtk3 },
                { dir .. "/gtk-4.0/gtk-dark.css", gtk4 },
                { dir .. "/gtk-4.0/gtk.css",      gtk4 },
                { dir .. "/gtk-3.0/gtk.css",      gtk3 },
            }, written)
        end, function(name)
            if name then gsettings(INTERFACE, "gtk-theme", name, done) else done() end
        end)
    end)
end

-- KSharedConfig caches a KDE scheme by path, so Qt and Kirigami apps reload only under a new name.
-- qt6ct's directory watch sees the atomic rewrite of its config.
local function write_qt_scheme(text, done)
    file.read(QT6CT, function(conf, read_error)
        if not conf and not tostring(read_error):match("No such file") then
            log.warn("app colours:", read_error)
            return done()
        end
        conf = conf or ""
        alternate(conf:match("color_scheme_path=[^\n]*"), function(name) return SCHEMES .. name .. ".colors" end, text,
            function(name, written)
                local path = "color_scheme_path=" .. SCHEMES .. name .. ".colors"
                local updated, count = conf:gsub("color_scheme_path=[^\n]*", path, 1)
                -- Breeze paints with the palette; a Kvantum theme keeps its own colours.
                updated = updated:gsub("\nstyle=kvantum[^\n]*", "\nstyle=Breeze"):gsub("custom_palette=false",
                    "custom_palette=true")
                if count == 0 then
                    updated = updated .. "\n[Appearance]\n" .. path .. "\ncustom_palette=true\nstyle=Breeze\n"
                end
                write_files({ { SCHEMES .. name .. ".colors", text }, { QT6CT, updated } }, written)
            end, done)
    end)
end

-- The templates' roles beyond Material's.
local function derive(roles, dark)
    -- kitty's black and white swap on light so prompts stay readable.
    roles.ansi_black = dark and roles.surface_container_highest or roles.on_surface_variant
    roles.ansi_white = dark and roles.on_surface_variant or roles.surface_container_highest
    roles.adw = dark and "adw-gtk3-dark" or "adw-gtk3"
    roles.appearance = dark and "dark" or "light"
    -- A tone step away from the ground for kitty's bright colours; `inverse_` sits on `on_surface`,
    -- as Material's `inverse_primary` does, for starship's light segments; `tint_` is a muted line
    -- ground under `on_surface`, for Neovim's diff and search.
    for _, name in ipairs({ "primary", "red", "peach", "yellow", "green", "teal", "blue", "tertiary" }) do
        local hct = palette.hct(roles[name])
        roles["bright_" .. name] = palette.from_hct { hue = hct.hue, chroma = hct.chroma,
            tone = math.max(0, math.min(100, hct.tone + (dark and 8 or -8))) }
        roles["inverse_" .. name] = palette.from_hct { hue = hct.hue, chroma = hct.chroma, tone = dark and 40 or 80 }
        roles["tint_" .. name] = palette.from_hct { hue = hct.hue, chroma = hct.chroma / 2, tone = dark and 25 or 90 }
    end
    -- Bars and frames sit a step out from the content: darkest in dark mode, a darker container in
    -- light, where `surface_container_lowest` is the whitest.
    roles.chrome = roles[dark and "surface_container_lowest" or "surface_container_high"]
    -- Text on a status fill: the scheme's darkest or lightest ink, whichever reads.
    for _, name in ipairs({ "red", "yellow", "green" }) do
        roles["on_" .. name] = theme.text_contrast(roles[name], dark and roles.surface or roles.on_surface,
            dark and roles.on_surface or roles.surface)
    end
    -- Discord's button text is white in both modes, so its fill sits at tone 40.
    local accent = palette.hct(roles.primary)
    roles.brand_fill = palette.from_hct { hue = accent.hue, chroma = accent.chroma, tone = 40 }
    return roles
end

local function colour_apps(choice, compositor, done)
    local dark = choice.dark
    local function roles_in(mode) return derive(theme.roles_of(choice, mode), mode) end
    local roles = roles_in(dark)
    -- Plus the GTK theme and the Qt scheme.
    local pending, gtk4_changed = #TARGETS + 2, false
    local function settle()
        pending = pending - 1
        if pending > 0 then
            return
        end
        gsettings(INTERFACE, "color-scheme", dark and "prefer-dark" or "prefer-light", function()
            if gtk4_changed then
                process.detach("sh", { "-c", LIBADWAITA_REFRESH })
            end
            done()
        end)
    end
    local function with_template(name, use)
        file.read(TEMPLATES .. name, function(template, read_error)
            if not template then
                log.warn("app colours:", read_error)
                return settle()
            end
            use(template)
        end)
    end
    with_template("gtk4-colours.css", function(colours)
        with_template("gtk-theme.css", function(template) write_gtk_theme(template, colours, roles, settle) end)
    end)
    with_template("mantle.colors", function(template) write_qt_scheme(render(template, roles), settle) end)
    for _, target in ipairs(TARGETS) do
        if target.compositor and target.compositor ~= compositor then
            settle()
        else
            with_template(target.template, function(template)
                local text = render(template, roles)
                if target.encode then
                    text = target.encode(text, render(template, roles_in(not dark)), dark)
                end
                file.write(target.out, text, nil, function(written, write_error)
                    if write_error then
                        log.warn("app colours:", write_error)
                    elseif written then
                        gtk4_changed = gtk4_changed or target.gtk4 == true
                        if target.reload then
                            process.detach(target.reload[1], target.reload[2])
                        end
                    end
                    settle()
                end)
            end)
        end
    end
end

-- `choice` is what `theme.roles_of` reads plus `dark`; `config/wallpaper_colours.lua` returns it, so the
-- shell rebuilds the same roles. `done` runs unless that write reloads the shell.
return function(choice, compositor, done)
    file.write(mantle.config_dir .. "/config/wallpaper_colours.lua",
        string.format("-- Generated by lib/app_colours.lua.\nreturn json.decode(%q)\n", json.encode(choice)), nil,
        function(changed)
            if not changed then colour_apps(choice, compositor, done) end
        end)
end

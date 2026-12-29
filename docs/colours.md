# App colours

| Topic | Rule |
| --- | --- |
| App colours | `lib/colour_choice.lua` picks the colours from the first screen's wallpaper or a preset; `lib/app_colours.lua` fills `templates/` with them and writes `config/wallpaper_colours.lua` (gitignored, reloads the shell). Settings and the wallpaper picker set the source (`colour_source`: the wallpaper, or a `config/colour_presets.lua` scheme on Catppuccin's slot names), the wallpaper style (`colour_style`), dark or light (`colour_scheme`, also `mantle call colours.mode`) and the accent: per wallpaper among Score's candidates (`colour_accents`), per preset by name (`colour_preset_accents`). Add a role to `theme.roles` or a template. Once per host, outside the repo: Vesktop's `enabledThemes` to `mantle.css` and `themeLinks` to empty (while it is closed), Zen's `chrome/userChrome.css` on GTK system colours plus `zen.theme.use-system-colors`, Thunderbird's theme to System |

## Colour traps

| Trap | Fix |
| --- | --- |
| Upstream qt6ct never reports a colour scheme, so Qt apps that check dark mode pick light; Kirigami apps (KDE Connect) read only a KDE `.colors` scheme | `qt6ct-kde` with a `.colors` scheme; keep `QT_QPA_PLATFORMTHEME=qt6ct` |
| qt6ct-kde's KDE icon engine drops `-symbolic` when the theme has the full-colour icon, so Telegram (`org.telegram.desktop-symbolic`) shows its colour tray icon and hides "Use monochrome icon" | `arch-install.sh` links Tela's `telegram*-panel.svg` under those names in `~/.local/share/icons/Tela-circle-dracula` |
| `GTK_THEME` in the environment overrides every GTK theme and libadwaita colour | Never set it; `lib/app_colours.lua` sets the theme through gsettings |
| Running apps never re-read colours under the same name: KSharedConfig caches a `.colors` by path, GTK3 reloads its user `gtk.css` never and its theme only on a name change. GtkSourceView never rescans at all, so Text Editor recolours on its next launch | Alternate `Mantle-A`/`Mantle-B` copies (KDE scheme in `qt6ct.conf`, GTK theme in gsettings) |
| GTK4 re-reads `~/.config/gtk-4.0/gtk.css` imports only when a portal preference changes; a `color-scheme` flip flashes every app light | Colours in an import; flip `org.gnome.desktop.a11y.interface reduced-motion` for 50 ms |
| A GTK3 theme without `gtk-3.0/gtk-dark.css` falls back to Adwaita in dark mode | Ship `gtk-dark.css` |
| Zen (Gecko) follows the GTK theme live only through system colours in `userChrome.css`, and pairs `AccentColor`/`AccentColorText` differently per mode; web content gets stand-ins, not GTK colours | Accent as `LinkText` (adw-gtk3's `accent_color`; Zen 1.23.4b dropped `-moz-nativehyperlinktext`, so every declaration using it goes transparent), surfaces as `-moz-dialog`/`Field`/`-moz-headerbar`; leave `userContent.css` static |
| Zen's folder icons and selected tab fill through `light-dark(color-mix(var(--zen-primary-color)))`; with that on a system colour, Gecko drops them when the GTK theme and colour scheme flip together, until a restart | Override `--zen-folder-behind-bgcolor`, `-front-bgcolor`, `-stroke` and `--tab-background-color-selected` (on `zen-workspace`) in `userChrome.css` without `light-dark()` |
| Vencord watches `quickCss.css` as a file, so the watch dies at the first atomic write (`file.write` renames) | Write a theme into the watched `themes/` directory instead |

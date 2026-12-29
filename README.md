<h1 align="center">Mantle Shell</h1>

<p align="center">
  Lua desktop shell for Wayland built on the <a href="https://github.com/anasgets111/mantle">Mantle engine</a>, with Arch Linux dotfiles for Hyprland and Niri.
</p>

<p align="center">
  <img alt="GitHub last commit" src="https://img.shields.io/github/last-commit/anasgets111/dotfiles?style=for-the-badge&labelColor=101418&color=9ccbfb" />
  <img alt="GitHub repo size" src="https://img.shields.io/github/repo-size/anasgets111/dotfiles?style=for-the-badge&labelColor=101418&color=d3bfe6" />
  <img alt="Lua Lines" src="https://img.shields.io/endpoint?url=https%3A%2F%2Fghloc.vercel.app%2Fapi%2Fanasgets111%2Fdotfiles%2Fbadge%3Ffilter%3D.lua%2524&style=for-the-badge&label=Lua%20Lines&labelColor=101418&color=b8dceb" />
  <a href="./LICENSE"><img alt="License: GPLv3" src="https://img.shields.io/badge/License-GPLv3-9ccbfb?style=for-the-badge&labelColor=101418" /></a>
</p>

## Preview

https://github.com/user-attachments/assets/038ee763-d7b6-4df9-9f79-2f131d4f0dcd

## The shell

- [`mantle/`](mantle/.config/mantle/shell.lua) holds the shell config. The upstream engine provides the `mantle` binary, Lua API, and capabilities.
- Hyprland and Niri launch it at login and bind shortcuts to `mantle toggle` and `mantle call`.
- Saving any `.lua` file under `~/.config/mantle` reloads the shell in place. An invalid edit keeps the active scene running and surfaces the error in the bar.

| Area | Includes |
| --- | --- |
| Bar | Workspaces, Hyprland scratchpads, active window, keyboard layout, tray, clock, weather, privacy, battery, volume, network, Bluetooth, updates, recording |
| Panels | Audio mixer, network, Bluetooth, media, calendar, notification history, system info, pacman and dev-tool updates, recording, power |
| Launcher | One search for apps, open windows, actions, settings, sums, currency and the web; a tab each for apps, windows, actions and wallpapers |
| Overlays | Notifications, OSD, polkit agent, Bluetooth pairing, lock screen |
| Idle | Displays off, lock, suspend, set in Settings. Replaces Hyprlock, Hypridle, Swaylock, and Swayidle |
| Wallpaper | Per output, shader transitions (`disc`, `pixelate`, `portal`, `stripes`, `wipe`), picker, Niri overview backdrop |
| Power | Charger OSD, low-battery notifications, automatic suspend |

## Requirements

| For | Needs |
| --- | --- |
| Shell | [Mantle engine](https://github.com/anasgets111/mantle) binary |
| Compositor | Hyprland 0.56+ (Lua config) or Niri |
| Deployment | Arch Linux, Git, GNU Stow |
| Fonts | CaskaydiaCove Nerd Font Propo, Material Symbols Rounded, JetBrainsMono Nerd Font Mono, Noto Sans, Noto Color Emoji |
| Shell helpers | `curl`, `cava`, `libnotify`, `wl-clipboard`, `xdg-utils`, `gpu-screen-recorder`, `slurp` |
| Screenshots on Hyprland | [`hdrshot`](bin/.local/bin/hdrshot) using `hyprshot`, `satty`, `wl-copy`, `flock` |

## Installation

> [!WARNING]
> Back up existing dotfiles first; GNU Stow will not overwrite conflicting files. Review [Configuration](#configuration) for hardware and user-specific paths.

1. **[Install the engine](https://github.com/anasgets111/mantle).** Version 0.22.0 or newer, required before launching the shell: on an older one the launcher does not open.

2. **Stow core packages.**

```bash
git clone https://github.com/anasgets111/dotfiles.git
cd dotfiles
mkdir -p ~/.local ~/.config/systemd/user ~/.config/uv ~/.config/containers/containers.conf.d   # or apps write into the clone
stow -d . -t "$HOME" mantle hypr niri home config xdg-desktop-portal bin
```

3. **Stow optional packages.**

```bash
stow -d . -t "$HOME" fish nvim zed kitty mpv btop             # shell, editors, terminal, player, monitor
stow -d . -t "$HOME" ghostty alacritty foot wezterm nushell   # alternative terminals and shells
stow -d . -t "$HOME" containers                               # Podman; sets Cloudflare DNS for every container
bin/sync-skills --install-hooks                               # agent rules and skills for Claude and Codex
```

4. **Build the two programs the compositors start.** The second is for Hyprland only.

```bash
rustup default stable
cargo install --git https://github.com/anasgets111/kdeconnect --branch dev kdeconnect-service   # phone link
cargo install hyprland-per-window-layout                                                        # keyboard layout per window
```

Unstow packages with `stow -d . -D -t "$HOME" <package>`. The `home` package provides `~/.stowrc` pointing at `/mnt/Work/1Progs/Dots`; change it for a clone elsewhere. It allows `stow` and `stow -D` to run from any directory without `-d` or `-t`. [`arch-install.sh`](bin/.local/bin/arch-install.sh) automates the full Arch install and stow setup for my machines. It can also install the [Paper](https://github.com/anasgets111/mantle-paper) desktop for someone else, with groups of apps to pick from.

## Keybinds

Core shortcuts. Full mappings live in [`keybinds.lua`](hypr/.config/hypr/config/keybinds.lua) for Hyprland and the `binds` block of [`config.kdl`](niri/.config/niri/config.kdl) for Niri.

| Keys | Action |
| --- | --- |
| `Super+Space` | Launcher |
| `Super+Shift+W` | Wallpaper picker |
| `Super+Ctrl+P` | Settings, on Sleep and power |
| `Super+L` | Lock (`loginctl lock-session`) |
| `Print` / `Ctrl+Print` | Screenshot region / output |
| `Shift+Print` | Start or stop recording |
| `Super+M` | Mute microphone |
| `Alt+Shift` | Next keyboard layout |

## Configuration

| What | Where |
| --- | --- |
| Monitors, including an ICC profile | [`monitors.lua`](hypr/.config/hypr/config/monitors.lua), or outputs in [`config.kdl`](niri/.config/niri/config.kdl) |
| Startup apps | [`startup.lua`](hypr/.config/hypr/config/startup.lua), or `spawn-at-startup`/`spawn-sh-at-startup` in [`config.kdl`](niri/.config/niri/config.kdl). Niri's login PATH lacks cargo's bin folder, so the `mantle` line adds it |
| Wallpaper folder | `wallpaper.FOLDER` in [`lib/wallpaper.lua`](mantle/.config/mantle/lib/wallpaper.lua) |
| Colours, sizes, fonts | [`config/theme.lua`](mantle/.config/mantle/config/theme.lua), `fonts` table in [`shell.lua`](mantle/.config/mantle/shell.lua) |
| T3 Code colours | Mantle generates both appearances in `~/.t3/userdata/themes/mantle.json`; select once with `t3 theme set mantle`. T3 reloads changes live |
| Update-panel tools | [`config/dev_tools.lua`](mantle/.config/mantle/config/dev_tools.lua) |
| Editor stubs | `workspace.library` in [`.luarc.json`](.luarc.json), pointing at the engine's `lua-meta` |
| Weather location | Derived from system timezone |
| Runtime state | `~/.local/state/mantle/state.json` |

## Repository layout

| Path | Contents |
| --- | --- |
| `mantle/` | `components/`, `config/`, `lib/`, `modules/`, `shaders/`, and app colour `templates/` |
| `login/` | Login screen for greetd, installed with `just login`. Not a stow package |
| `hypr/`, `niri/` | Compositor configurations for Hyprland and Niri |
| `home/`, `config/` | Shell profile, `.stowrc`, XDG, Fastfetch, uv |
| `fish/`, `nushell/`, `nvim/`, `zed/` | Shells and editors |
| `kitty/`, `ghostty/`, `alacritty/`, `foot/`, `wezterm/` | Terminals |
| `mpv/` | mpv config and scripts |
| `btop/` | Resource monitor config; Mantle generates its theme |
| `bin/` | Install, backup, and screenshot scripts |
| `containers/`, `xdg-desktop-portal/` | Podman settings and Hyprland portal choices |
| `agents/`, `docs/` | Agent rules, skills and notes on this repo |
| `NixConfig/` | Inactive NixOS flake for an NVIDIA/Hyprland and an Intel/Niri machine |

## Credits

Inspiration and reference shells:

- [DankMaterialShell](https://github.com/AvengeMedia/DankMaterialShell/)
- [Noctalia](https://github.com/noctalia-dev/noctalia)
- [caelestia](https://github.com/caelestia-dots/shell)
- [HyprlandDE](https://github.com/ryzendew/HyprlandDE-Quickshell)

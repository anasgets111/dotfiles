# Tools

## Commands

| Command | Use |
| --- | --- |
| `just` | Gate before done: `lua` (parse + format), `types` (LuaLS on the root `.luarc.json`), `mantle`. `just fmt` formats |
| `mantle check -c mantle/.config/mantle` | Run after every edit (`just mantle`). Evaluates the config with no Wayland and no subprocesses, then lays it out twice: every capability `nil`, then one sample push each (one-entry lists). Writes no state |
| `mantle log [-f]` | Running shell output. Debug from Lua with `log.debug(...)`, `log.info(...)`, `log.warn(...)`: stamped with time and level, unlike a bare `print()` |
| `luac5.4 -p file.lua` | Syntax check. Plain `luac` is Lua 5.5 |
| `hyprctl repl '<lua>'` | Evaluate `hl.*` in the running Hyprland without a reload |
| `shellcheck script.sh` | Lint Bash |

## Paths

| Path | Holds |
| --- | --- |
| `mantle/.config/mantle/demo/` | Effects demo run as its own instance (`mantle -c`), sharing `config/`, `components/` and `lib/` through symlinks. Not required by `shell.lua`, but its edits still reload the main shell |
| `bin/.local/bin/arch-install.sh` | Full Arch install: Wolverine, Mentalist or a new host detected from its hardware |
| `home/.profile` | XDG dirs, NVIDIA env, Wayland toolkit config, PATH |
| `home/.stowrc` | Points stow at this repo and `~` |
| `.luarc.json` | One LuaLS config for the mantle, Hyprland, Neovim and mpv Lua |
| `fish/.config/fish/conf.d/various.fish` | Custom fish functions |
| `.local_secrets/` | Gitignored secrets; `.gitconfig` symlinks here |

The default terminal resolves through `xdg-terminal-exec`.

## Tooling traps

| Trap | Fix |
| --- | --- |
| Stow folds a target directory that does not exist yet (`~/.local`) into one symlink to the repo, so apps write into Dots | Create it first; `arch-install.sh` runs `mkdir -p ~/.local` before stow |
| Zed reads only the root `.luarc.json`; nested ones are ignored | Keep all Lua settings in the root file |
| LuaLS builtin `os` types reject valid mantle `os.time` calls | Keep builtin `os` and `debug` disabled in `.luarc.json` |
| A running LuaLS ignores `runtime.*` changes | Restart the language server |
| Hyprland 0.56 parses its socket as Lua, so `hyprctl dispatch exit` fails | `hyprctl dispatch 'hl.dsp.exit()'` |
| Hyprland 0.56.1 fades mapped `Top` surfaces when fullscreen starts, but not ones mapped after | Handle both on Hyprland; Niri does neither |
| A niri workspace switch hands an `OnDemand` layer's keyboard to a window | `Exclusive` on niri (`modules/global/modal_host.lua`) |
| Hyprland's auto HDR exit rebuilds the monitor's colour description a frame after fullscreen ends, dropping an ICC profile restored before it; an `hl.monitor` change waits for a rendered frame | Restore with a config reload from a delayed recheck (`hl.timer`, `config/monitors.lua`) |
| Hyprland writes `hyprland.log` with a delay, so a read right after an event can miss it | Follow `hyprctl rollinglog -f` |
| `niri msg action spawn` passes an activation token that overrides `open-focused false` | Spawn through `env -u XDG_ACTIVATION_TOKEN`, then focus explicitly |
| `niri --config x validate` is rejected | `niri validate --config x` |
| `niri msg action screenshot*` posts a notification, which joins the popup stack and shifts later captures | Dismiss or crop it before judging notification layout |
| Agent tool shells can evaluate under zsh, where bash syntax (`declare -A`) fails | Wrap scripts, monitors and background commands in `bash -c '...'`; bash or fish, never zsh |
| `systemd-run --scope` rejects `--pipe`, and fixed-name scopes linger after exit | Transient service with `--pipe --collect` |

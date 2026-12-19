## Project

- Arch Linux dotfiles for Hyprland (Lua config) and Niri, deployed with GNU Stow. Arch is authoritative for packages, runtime and installation.
- The shell is `mantle/.config/mantle/`, a Lua 5.4 config for the upstream Mantle engine; this repo holds only the Lua.
- `NixConfig/` is inactive. Ignore it unless asked; never use it as context or sync it with Arch.
- The Pond shell lives in its own repo, `mantle-pond` (in `mantle-shells/mantle-pond`, next to the engine repo). Keep Pond code and Pond-only hooks out of this one.
- `.local_secrets/` holds gitignored secrets; `.gitconfig` symlinks there. Keep it out of git.
- Pushing is always the user's explicit call. Asking for a new rule is that call for the rule's own commit (global rules).

## Commands

- **Never run `stow` or start the shell** (`mantle`, `mantle -d`) unless told to.
- Saving a `.lua` reloads the running shell in place. A failed reload keeps the last scene and shows the error in the bar. Edits under `mantle/.config/mantle/demo/` reload the main shell too.
- **Never run `mantle init`**, and ignore the "stubs differ" warning: `.luarc.json` reads the engine checkout's `lua-meta`. For fresh types, pull the engine repo.
- **The live shell is the user's desktop.** Confirm with the user before forcing state (`mantle set`, `mantle input`) or sending test notifications. Snapshot with a bare `mantle set` right before, and restore from that snapshot only. Before live tests, read `docs/live.md`.
- Run `just mantle` (`mantle check -c mantle/.config/mantle`) after every edit.
- Run `just` before calling work done. `just fmt` formats.
- For logs, syntax checks, REPL, lint, paths and Stow, LuaLS, Hyprland, Niri or systemd traps, read `docs/tools.md`.
- Use bash or fish, never zsh: wrap Bash scripts, monitors and background commands in `bash -c '...'`.

## Engine

- The upstream checkout is `/mnt/Work/0Coding/1Rust/mantle`. Read it; never edit it from here unless asked to.
- Flag a real engine gap instead of working around it, phrased as a general feature. Never ask to trim an engine feature because no config here uses it.
- After a breaking engine change lands, migrate this config on the new build per `docs/shell.md`.

## Shell

Before editing the Mantle Lua, read `docs/shell.md`.

- A running system update has no cancel, on purpose; don't add one unasked.
- `fonts` is read once at startup: a font change shows only after a restart the user allows.
- For wallpaper colours, presets or app theming (Qt, GTK, Zen, Vencord, tray icons), read `docs/colours.md`. Never edit a generated colour file, and never set `GTK_THEME`.
- For panels and modals, read `docs/panels.md` and use `impeccable`.

## Ponytail

Here, on top of the `ponytail` skill:

- No test files: verify with `just` and by driving the live shell (with the user's OK).
- Delete dead, redundant and duplicated code around the change.
- Before new code, check whether the Lua API, a capability or an installed tool covers it.
- Every UI iteration passes the interaction checks in `docs/panels.md`.

## Lessons learned

- Record only non-obvious failures likely to recur: what fails, why, what to do instead. Name a version only when the behavior is version-bound. They go in the `docs/` file for their area.
- After edits, delete the stale comments, docs and entries here that the work exposed. Delete obsolete guidance rather than adding exceptions.

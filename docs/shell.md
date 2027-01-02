# Shell (Mantle Lua config)

## Engine reference

| Question | Read |
| --- | --- |
| What a config can declare and call | `docs/introduction.md`, then `docs/guide/`, `docs/nodes/`, `docs/surfaces/` |
| Capability fields and actions | `lua-meta/mantle.lua` (generated), `docs/capabilities/<name>.md` |
| Node and surface properties | `lua-meta/nodes.lua`, `lua-meta/surfaces.lua` |
| Lua change or engine gap | `docs/roadmap.md` |
| Terms (generation, named state, capability) | `docs/glossary.md`; engine-internal ones in `CONTEXT.md` |

After a breaking engine change lands (a general Lua form replacing a special case, typed
`Breaking` in the engine changelog), migrate this config on the new build: grep
`mantle/.config/mantle` for each old name, then run `mantle -c mantle/.config/mantle check`.

## Structure

```
mantle/.config/mantle/
  shell.lua     Entry: font chain, requires modules, returns the surface list
  config/       Tokens: theme.lua (wallpaper Material roles or a preset), colour_presets.lua, icons.lua, dev_tools.lua, cava (the visualizer's cava config)
  components/   Reusable widgets with no domain state; hover, press and drag state is keyed by `slot` or `name`, so keep those unique
  lib/          Node-free domain logic and state; ui_state owns navigation, disclosure owns panel resets
  modules/      bar/{indicators,panels}, global/, notification/, osd/, shell/panel_host.lua
  shaders/      `.frag` sources compiled by the engine at runtime: wallpaper transitions, the glass cards, the media visualizer
  templates/    App colour files `lib/app_colours.lua` fills from the wallpaper
```

## Patterns

| Topic | Rule |
| --- | --- |
| Signals | Pass the signal itself to keep a property live; `:get()` is a snapshot. Derive with `:map`, `computed`, `delay`, `pulse` |
| Hydration | `:get()` and `on_change`'s `previous` read `nil` until a capability's first push. `:map(fn, before)` and `computed(deps, fn, before)` skip `fn` and hold `before` until every capability they list has pushed, so pass `before` instead of guarding. A map over a derived signal still gets that signal's `nil` |
| Actions | `mantle.audio:set_volume(id, 50)` returns nothing. Observe state for the outcome |
| Keybinds | Navigation state lives in `lib/ui_state.lua`; domain state stays with its owning `lib/` module; `action(name, fn)` backs `mantle call`. A rename also updates `hypr/.config/hypr/config/keybinds.lua` and `niri/.config/niri/config.kdl` |
| Transient UI | Bar panels share the always-shown `bar` surface, so `reset_on_close` never fires there: declare a disclosure with `disclosure.state` from `lib/disclosure.lua`, which resets on every panel open. A modal resets its state in `ui_state.on_modal_close`, or on open where the fade-out would show it (the launcher), and lists its scrolls in `reset_on_close` |
| Actions to search for | The file that owns a feature calls `actions.add` (`lib/actions.lua`) once: a name, the words people look for it by, its state and what it runs. The same functions serve its panel. The launcher and the search of Settings read that list, which closes when the launcher loads, last in `modal_host.lua`; an `add` after that is an error. The launcher draws the actions, and under Everything also the settings `lib/settings.lua` `find` names that no action does; its `open(page, row)` is the one way to a settings page. A setting that is an action gives `settings.add` a `run`, which its search result calls, and `does`, which says what will happen; a search that finds nothing goes to `ui_state.open_launcher(kind, text)` |
| Persistence | One `persistent_table` in `lib/store.lua` (`~/.local/state/mantle/state.json`). Add keys to its `defaults` |
| Processes | `process.run` dies with the generation, `process.detach` outlives the shell, `session_process` survives reloads but captures no output: have it write a log and read that (`lib/dev_tools.lua`) |
| Compositor | Per-compositor commands go in `lib/compositor.lua`; behavior reads `mantle.workspaces:get().compositor` |
| Theme | `config/theme.lua` tokens and `config/icons.lua` glyphs. Never hardcode colours, sizes or spacing |
| Type | Inter first in `fonts`, then Noto Sans Arabic, then the Nerd Font for the glyphs they lack, whose own stretched Arabic would win before it. The colour emoji stand anywhere: the engine picks them by what the text asks for, so a one-colour icon that is an emoji needs U+FE0E. Only the first family loads its bold by itself, so the Arabic one is listed in `files` too. `theme.mono_font` only for command output. `cell { bold = true }` is weight 600; a text run's `bold` is always 700 |
| Shaders | A new `shaders/wallpaper_<name>.frag` shows under Settings, Appearance, Transition effect as `<name>`; other `.frag` files stay out of it. Add a `lib/wallpaper.lua` row only for non-zero uniforms |

## Login screen

`login/` is a greetd login screen drawn like the lock screen. It is not a stow package: `just login`
copies it to `/etc/greetd`, owned by root, and turns it on, so an edit here or to a shared component shows only after
running it again. The shell compares the two with `login/hash.sh` at each reload and offers the copy in a card
(`modules/global/login_update.lua`) when what the screen loads differs. `config/theme.lua`, `config/icons.lua` and
`lib/util.lua` are left out, since they change most days: run `just login` when one of them changes the screen. Nothing under it reloads the main shell.

| Part | Role |
| --- | --- |
| `shell.lua`, `synced.lua` | The screen, and the picture, colours and clock format `lib/login_theme.lua` copies to `/var/lib/mantle-login` |
| `config`, `components`, `lib`, `shaders` | Links to the desktop shell's. The greeter's account has no home of yours: nothing it draws may read `$HOME` or `lib/store.lua` |
| `system/start` | Starts the first compositor installed, niri then Hyprland, and in it the engine pacman installs, which can be older than your own build: what the screen loads must work on both. Keep `mantle-bin` installed, and after a breaking engine update run `just login` before a restart |
| `system/niri.kdl`, `system/hyprland.lua` | The login's own compositor configs; the desktop's are not read |
| `setup.sh` | Run by `just login` through sudo and by the card through pkexec. Installs all of it and enables greetd |

Log in to "Hyprland (uwsm-managed)": it hands the whole login environment to user services, while plain
Hyprland passes on a short fixed list. Variables that apps need go in `~/.profile`, since greetd runs no fish.

`systemctl restart greetd` closes the desktop of whoever logged in through it. If the login screen
fails at boot: Ctrl+Alt+F3, log in, `sudo systemctl disable greetd`, reboot to a text login. Its log: `journalctl -b -t greeter`.

## Mantle Lua traps

| Trap | Fix |
| --- | --- |
| The VM has no `io`, `debug` or FFI; `os` has only `time`, `date`, `clock`, `getenv` | Shell out with `process.run` |
| `require` returns a second value, the path, so as the last item of a table constructor it adds a string entry | Bind modules to locals first, or wrap the call: `(require(...))` |
| `:map`, `computed`, `on_change`, `action` and `timer` bodies log a warning past 2.5 ms of CPU and raise an error past 50 ms (`exceeded the 50ms CPU limit`) | Keep them cheap; build nodes once and let a map only pick between them |
| The engine runs a derived signal's function again on every read, seven times for one opening of the launcher | Keep the last answer of a dear one by its input table, which stays the same between pushes (`launcher/apps.lua`) |
| A node keeps its properties until a signal it read is written. `os.time()`, `os.date()` with no time, or a local read in a map stays at its last answer | Derive time from `mantle.clock`; keep changing values in a `state` |
| A signal nested in `children`, a `list`'s `items`, a structural field (a panel's `anchor`) or a table a signal returns does not resolve; elsewhere in a property table it does | Derive the whole value there |
| A node rejects unknown fields (`node.expanded = x`) only when its subtree resolves, so `mantle check` misses ones under a closed panel | Export signals from a `lib/` module, never on a node; check `mantle log` after opening the panel |
| `text_align` `"start"` and `"end"` follow the words, so an Arabic name in a `fill` cell goes to the far end, away from its icon | `util.name(text)`; `panel_row` and `hero` titles have it, text runs do not |
| A `clip = "box"` as tall as its text cuts the dots under the last Arabic line, which turns ي into ى | Pad the clip and take it back with a negative margin, as `words` in `notification_card.lua` does |
| A `row` gives a text without a `width` all the room its words ask for, so `wrap` never starts and the parent cuts it | Put it in a `rect` with `width = "fill"`, as an urgent pop-up's words |
| `visible = false` keeps a frozen subtree | Switch views through `children` |
| `clip` defaults to `"none"`, except `"box"` on a surface or a `scroll` viewport: elsewhere children, shadows and transforms paint past a box | Set `clip = "box"` where a box must cut: a fill hiding its label copy, a slide-in, an animated width |
| A `row`'s `align_h` packs its children and also places the row in a stacking parent, so a fixed-width row centres itself | Wrap it in a `rect` (or `width = "fill"`) to centre only the children |
| Named state resets when its scalar seed changes; a table seed's new keys stay `nil` in the kept value | Keep the seed stable; read an added key as maybe `nil` |
| A `state` table with sparse integer keys (notification ids) works in Lua but is missing from `mantle set` | Key it by `tostring(id)` |
| `process.run` reports a command missing from `PATH` as `on_exit(nil)`, the same as a reload's kill | Run it through `env --`, which exits 127 and says why |
| `timer`, `action` and `on_change` last one evaluation | Expect them to re-register on every reload |
| `geometry` readers resolve again only once every running size on the surface settles, and a node's rect is empty while it is not drawn | Animate a natural size by leaving it unset; copy a rect into a local if it is needed after the node goes |
| A size left unset eases to a new natural value, but has none to start from when it is then set | Give that `animate` entry a `from` |
| UPower's `PendingCharge` also follows `Discharging` | Only `Charging` to `PendingCharge` means charging stopped (`modules/global/power_events.lua`) |
| A looping `width` or `height` never settles, so a content-sized parent that eases (the panel glass) snaps instead | Loop `translate`, which only paints (`components/meter.lua`) |
| `delay` and `pulse` (so `util.linger`) read their source when made: inside a `child` or `:map` function, each change rebuilds them and the exit animation is lost | Make them at the top level and derive a `computed` from them inside |

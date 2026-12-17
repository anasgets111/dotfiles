# Shell (Mantle Lua config)

## Engine reference

Upstream checkout at `/mnt/Work/0Coding/1Rust/mantle`. Read it; never edit it from here unless asked to.

| Question | Read |
| --- | --- |
| What a config can declare and call | `docs/introduction.md`, then `docs/guide/`, `docs/nodes/`, `docs/surfaces/` |
| Capability fields and actions | `lua-meta/mantle.lua` (generated), `docs/capabilities/<name>.md` |
| Node and surface properties | `lua-meta/nodes.lua`, `lua-meta/surfaces.lua` |
| Lua change or engine gap | `docs/roadmap.md`. Flag a real engine gap instead of working around it. Phrase it as a general feature; never ask to trim an engine feature because no config here uses it |
| Terms (generation, named state, capability) | `docs/glossary.md`; engine-internal ones in `CONTEXT.md` |

After a breaking engine change lands (a general Lua form replacing a special case, typed
`Breaking` in the engine changelog), migrate this config on the new build: grep
`mantle/.config/mantle` for each old name, then run `mantle -c mantle/.config/mantle check`.

## Structure

```
mantle/.config/mantle/
  shell.lua     Entry: font chain, requires modules, returns the surface list
  config/       Tokens: theme.lua (wallpaper Material roles or a preset), colour_presets.lua, icons.lua, dev_tools.lua
  components/   Reusable widgets with no state of their own
  lib/          Node-free domain logic and state; ui_state owns navigation, disclosure owns panel resets
  modules/      bar/{indicators,panels}, global/, notification/, osd/, shell/panel_host.lua
  shaders/      `.frag` sources compiled by the engine at runtime: wallpaper transitions, the launcher rail, the clock panel's sky
  templates/    App colour files `lib/app_colours.lua` fills from the wallpaper
```

## Patterns

| Topic | Rule |
| --- | --- |
| Signals | Pass the signal itself to keep a property live; `:get()` is a snapshot. Derive with `:map`, `computed`, `delay`, `pulse` |
| Hydration | Capabilities read `nil` until the first push. Every map handles `nil` |
| Actions | `mantle.audio:set_volume(0.5)` returns nothing. Observe state for the outcome |
| Keybinds | Navigation state lives in `lib/ui_state.lua`; domain state stays with its owning `lib/` module; `action(name, fn)` backs `mantle call`. A rename also updates `hypr/.config/hypr/config/keybinds.lua` and `niri/.config/niri/config.kdl` |
| Transient UI | Bar panels share the always-shown `bar` surface, so `reset_on_close` never fires there: declare a disclosure with `disclosure.state` from `lib/disclosure.lua`, which resets on every panel open. A modal resets its state in `ui_state.on_modal_close` and lists its scrolls in `modal { reset_on_close }` |
| Persistence | One `persistent_table` in `lib/store.lua` (`~/.local/state/mantle/state.json`). Add keys to its `defaults` |
| Processes | `process.run` dies with the generation, `process.detach` outlives the shell, `session_process` survives reloads |
| Compositor | Per-compositor commands go in `lib/compositor.lua`; behavior reads `mantle.workspaces:get().compositor` |
| Theme | `config/theme.lua` tokens and `config/icons.lua` glyphs. Never hardcode colours, sizes or spacing |
| Shaders | A new `shaders/wallpaper_<name>.frag` shows in the picker as `<name>`; other `.frag` files stay out of it. Add a `lib/wallpaper.lua` row only for non-zero uniforms |

## Demo instance

`mantle/.config/mantle/demo/` is an effects demo run as its own instance (`mantle -c`), sharing
`config/`, `components/` and `lib/` through symlinks. Not required by `shell.lua`, but its edits
still reload the main shell.

## Mantle Lua traps

| Trap | Fix |
| --- | --- |
| The VM has no `io`, `debug` or FFI; `os` has only `time`, `date`, `clock`, `getenv` | Shell out with `process.run` |
| `require` returns a second value, the path, so as the last item of a table constructor it adds a string entry | Bind modules to locals first, or wrap the call: `(require(...))` |
| `:map`, `computed`, `on_change`, `action` and `timer` bodies log a warning past 2.5 ms of CPU and raise an error past 50 ms (`exceeded the 50ms CPU limit`) | Keep them cheap; build nodes once and let a map only pick between them |
| A node keeps its properties until a signal it read is written. `os.time()`, `os.date()` with no time, or a local read in a map stays at its last answer | Derive time from `mantle.system`; keep changing values in a `state` |
| A signal nested in `children`, a `list`'s `source`, a structural field (a panel's `anchor`) or a table a signal returns does not resolve; elsewhere in a property table it does | Derive the whole value there |
| A node rejects unknown fields (`node.expanded = x`) only when its subtree resolves, so `mantle check` misses ones under a closed panel | Export signals from a `lib/` module, never on a node; check `mantle log` after opening the panel |
| `visible = false` keeps a frozen subtree | Switch views through `children` |
| `clip` defaults to `"none"`: children, shadows and transforms paint past a box | Set `clip = "box"` where a box must cut: a fill hiding its label copy, a slide-in, an animated width |
| A `row`'s `align_h` packs its children and also places the row in a stacking parent, so a fixed-width row centres itself | Wrap it in a `rect` (or `width = "fill"`) to centre only the children |
| Named state resets when its scalar seed changes; a table seed's new keys stay `nil` in the kept value | Keep the seed stable; read an added key as maybe `nil` |
| `process.run` reports a command missing from `PATH` as `on_exit(nil)`, the same as a reload's kill | Run it through `env --`, which exits 127 and says why (`lib/updates.lua`) |
| `timer`, `action` and `on_change` last one evaluation | Expect them to re-register on every reload |
| `fonts` is read once at startup | Ask the user to restart the shell after editing it |
| UPower's `PendingCharge` also follows `Discharging` | Only `Charging` to `PendingCharge` means charging stopped (`modules/global/power_events.lua`) |

# Live shell testing

- Open a panel with `mantle set panel_kind '"<kind>"'` then `panel_open true`. A `mantle input` click on a bar button runs its action: one started a recording, another set the volume to 120%.
- Test notifications: DND on, `notify-send -p` to record the ids, close exactly those, DND off.
- `mantle set`, `toggle`, `call <name>` drive live `state` and `action` names like a keybind; they change the live UI.

| Trap | Fix |
| --- | --- |
| `mantle input` takes surface-logical coordinates, and a surface anchored to every edge starts below the bar's exclusive zone | Subtract the bar height (`modal_host` sits 42 px down on 1440p) |
| `mantle input` never gives a surface the real keyboard, so `autofocus` in a pop-up works the first time and not again | Click the field before `type`; it is not a bug of the config |
| A sender that quits takes its action and Reply buttons along, so a pop-up from `notify-send` or `gdbus call` shows none | Send from a script that stays on the bus |

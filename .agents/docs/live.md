# Live shell testing

The live shell is the user's desktop. Confirm with the user before forcing state (`mantle set`,
`mantle input`) or sending test notifications. Snapshot with a bare `mantle set` right before, and
restore from that snapshot only.

- Open a panel with `mantle set panel_kind '"<kind>"'` then `panel_open true`. A `mantle input` click on a bar button runs its action: one started a recording, another set the volume to 120%.
- Test notifications: DND on, `notify-send -p` to record the ids, close exactly those, DND off.
- `mantle set`, `toggle`, `call <name>` drive live `state` and `action` names like a keybind; they change the live UI.

| Trap | Fix |
| --- | --- |
| `mantle input` takes surface-logical coordinates, and a surface anchored to every edge starts below the bar's exclusive zone | Subtract the bar height (`modal_host` sits 42 px down on 1440p) |

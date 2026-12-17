# Panels and modals

| Topic | Rule |
| --- | --- |
| Panels | Four bands, top down. `panel_header` first, its subtitle one live state line, trailing only a badge (count), `panel_action_icon` (verb) or `toggle` (the subject's power). Then one row of controls, `accent` `action_button`s; a radio anywhere is one `segmented` bar, never a row of tiles; every primary in a panel is that tinted glass, `solid` belongs to a modal's confirm, `danger` to the one action that ends something running. Then a flat body: `section_header` + `panel_row`s; "more" is always `panel_row { expanded }` in place, never a view swap; a `panel_card` only wraps a composite control (row + slider, status + meter, a table). Last, text buttons that conclude what the body showed. A modal is the same panel with a `theme.font.xl` masthead (`on_close` included), `lg` padding, `md` spacing and its one scroll area on an `outlined` card; a search modal's search bar is its masthead |

## Interaction checks, every iteration

- Interaction is part of polish, every iteration: a popup closes on outside click, Escape and opener re-click; the wheel changes sliders and volume; keyboard-only works; empty states and long text hold.

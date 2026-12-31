# Panels and modals

One part per job, all from `components/`. Read the file's header for its options before adding a new part.

| Job | Part |
| --- | --- |
| Name of the panel, its switch and its verbs | `panel_header { title, trailing }` |
| What the panel is about right now | `hero`: an icon or a big number, a name, one dim line, one button |
| Label over a group | `section_header`, or a header row from `util.add_section` in a `section_list` |
| A line | `panel_row`: 39 px, 48 px with a second line. `value` at the right, `hint` and `aside` only under the pointer |
| More about a line | `panel_row { expanded, details }`. It unfolds in place, never a view swap |
| On or off | `toggle`, which says On or Off |
| One of a few | `segmented` for words, `hug = true` where they are of unlike length, such as tabs; `tile` for pictures and devices, `size = "slim"` where the names are long |
| One of many, or a choice inside a row | `menu.toggle(rect, { id, title, options })`, one floating list for the whole shell. It hangs under the whole row it is about, never over half of it |
| A short fact or a key | `chip` |
| A verb | `action_button`: `main` for the one thing the panel is for, `danger` for ending something or what cannot be undone, plain for the rest, `size = "small"` inside a row |
| An action that cannot be undone | `action_button { confirm = "Forget?" }`: the first click asks in its place |
| A level | `slider`; the track is its whole range. A volume fills the track at 100, so everyday levels read true, and goes on to 150 as a red fill over it (`split_at`), in the volume card too; a drag gets there past the right end. `live` sends the value during the drag, where the person has to see it to choose. `line` keeps a tall drag target round a thin track, `thumb` is a dot for a level with a neutral middle |
| More rows than fit | `section_list`: whole rows, 28 px of the next one, a fade only on the edge that hides more |
| What the updater printed | `update_log`: `header` over a well from `wells(scroll name)`, in the Updates panel and page |
| Typing | `input`: the ring is focus, red and one line under it say what is wrong. The words stay in the field, except a password, which Lua never sees and Enter empties |
| What a dialog asks | `dialog_title`: 28 px while it fits a line, else 16 |
| Something about to happen | `countdown`, with a way to do it now and a way out |
| Something that came up by itself and wants an answer | `top_card`: at the top, over every window, without the keyboard. Leaving it alone is an answer too; `leaving` draws the time left. Two never show at once |
| Nothing to show | `panel_empty_state`: what is missing, and the button that fixes it |

## Rules

- Type: 11 labels and small facts, 13 everything, 16 titles, 20 modal titles, 28 heroes, 44 the one big number. Weight 600 for titles and names in use, 400 elsewhere. Sentence case.
- Grounds: glass for the panel, `FILL` for controls, `WELL` for fields, `ACCENT_LIGHT` for the selected plate (a thin `ACCENT` ring round a picture, which would hide it), `RED_FILL` for danger. No outline on a card, a button or a list. A ring is focus.
- A sheet over windows (a bar panel, the launcher, Settings) has a 1 px `GLASS_EDGE` inside its outline and a soft shadow.
- A panel hangs from the bar as one piece with it, so both have the same glass: never tint one.
- Text and icons sit on the panel's edge. A row's ground reaches `spacing.md` past it, so a card around rows needs that much padding.
- A ground stands as far from the top or bottom edge as from the sides. A row that ends a bar panel takes `foot = true`; a level that ends one takes the same `-spacing.md` below. A panel that ends in a button, a field or a well needs neither.
- Judge spacing under the pointer: a row that lights shows the room round what it holds. A control in a 39 px row that lights is no taller than a switch (`size = "small"`, `parts.choice`), and an icon button stays inside the panel's edge, so its ground has the same room on both sides.
- Peach means look here, red means wrong or ending, accent means chosen. A battery is green while it charges, yellow when low, red when nearly empty. Everything else is `FG` or `DIM`.
- Height between two groups reads as about 28 px whatever stands at its ends. A row brings about 12 px of its own air, so the `top` differs: `spacing.xl` for a label under a button, tiles or a bar, `lg` for a label under a level, `sm` for a label under a row, `xs` for a row that starts a group. A row about the hero, such as Details, sits right under it (`bottom = 0`).
- A panel keeps its height while it is used: an open fold takes its room from the list, in whole rows, give or take the peek.
- Say what a click does and what went wrong, in words. Never only an icon colour.
- `section_list` counts rows to end between them: pass `row_height`, or `height` on the item, for any row that is not 39 px, and `extra` for what an open row adds. The fade counts the same rows.

## Bar

- Every button is `modules/bar/button.lua`: a 25 px pill, clickable over the bar's whole height. `button.line` lays them out so no point beside one is dead: the ends of a capsule take half the gap to the next, and the outermost take the screen's edge. A click hands over the pill's rect (`ui_state.bar_rect`), not the wider box's. Pass `open` and the shared plate slides to it; a button never draws its own selected ground. What differs between screens is a function of the output, with the output in its `geometry` name.
- A box centred in another needs a size odd or even as its own, or its edges blur on half pixels: give its token `in_bar`, or `match` with the other size, in `config/theme.lua`. Sizes round differently on each screen, so draw a 1200 and a 1440 px high one.
- A panel opened from anywhere but its button goes through `ui_state.open_from_bar(kind)`, which hangs it from that button on the screen in use.
- Left click opens a panel or does the one thing the button is for, right click does the same or opens its settings. A middle click does something of its own or nothing. A click only a tooltip can teach is named in its second line. A button that only tells does not light. Where the bar is empty, a click closes the open panel.
- Icons say what is, in `FG`: outlined, or filled while on. In the accent it is on by your own hand, and what an app holds has that app's icon at the corner, over the glyph so the button keeps its width. Peach asks for a look, and `dot` marks something waiting.
- While there is a player, playing or not, the whole middle also opens Media once the pointer rests on it (`ui_state.peek_panel`): it goes when the pointer leaves both, never takes the keyboard or a click beside it, and a click on the middle pins it. No other button opens on hover.
- `tooltip { text, detail }`: a bold line, then dim ones. None shows while a panel is open, whose header it would cover. None shows on the button whose click just closed something (`ui_state.on_bar_click`), until the pointer comes back to it. Volume has none; the button widens to its number once the pointer rests, so its neighbours never move under a passing one.

## Motion

- `theme.motion` holds it: `open`, `close`, `resize` (folds, switching panels), `plate` (what slides to the chosen option), `hover` and the tooltip pair. Pass the entry whole.
- A plate slides, it never fades out here and in there.
- Do not drive a fold from `geometry`: its readers wait until every running size has settled, so the fold starts late. Leave `height` unset while open and animate it (`components/reveal.lua`).
- `animate.move` on the items of a list is on only while one comes or goes (`moving` in `lib/notification_state.lua`). It counts cards, not messages: one that comes or goes inside a card eases that card's height. Left on, each pass inside a fold holds back what is below it, which then slides into place late.
- Words that fold keep all their lines until the fold ends: the cut copy gives the height, the whole one paints over it (`components/notification_card.lua`).
- A leaving child keeps its room in a content-sized parent, which then snaps. Give that parent `height = "fill"` inside a `row` (`modules/shell/panel_host.lua`), so it closes up at once and the glass eases. Without a row, cap it with `max_height` or keep the exit near 80 ms.

## Modals

- The launcher and Settings share one glass of one size, which `modules/global/modal_host.lua` draws; a search in the launcher alone shortens it. Such a module returns `{ kind, width, height, body, keyboard }` and stands in the host's `modals`. `body` is its children: a header, one scroll area, a footer.
- Two `kind`s with one `id` are one page, as the launcher and its Wallpapers tab are, so each has its own key.
- `clear` leaves the desktop sharp where it is what the page changes. `overlay` is for a menu, which the glass would cut. `focus` is the field that gets the typing back after a click: a control made with `util.on_left` or `action_button` gives it back by itself, a handler of its own calls `util.clicked()` first. `back` closes what lies over the page, before a click outside closes the window.
- Any other modal is a `modal` card with a 20 px title, `lg` padding and one scroll area.

## Interaction checks, every iteration

- What looks like one target is one: a line of Settings does what its switch, list or button does, and neighbours leave no dead gap between them.
- Every button takes its real size in the layout. Never stack buttons in lines of text and hide the overlap with negative margins; give the button its own column. A negative margin only lines a glyph up with the panel's edge.
- A popup closes on outside click and opener re-click (a panel open by hover is pinned by its first), and on Escape when it holds the keyboard (a bar panel with nothing to type in leaves it to the window); the wheel changes sliders and volume; keyboard-only works; empty states and long text hold.
- A target is as large as what it looks like: a card answers up to its edges, and a word that is a button takes a few px round its letters, where a miss would open the row. What takes a button's place must not do the opposite, since a second click lands on it.
- What shows by itself over windows and has nothing to press is `hittable = false`, as the volume card. The gap between two cards takes no pointer, so what a hover holds outlasts it (`held` in `lib/notification_state.lua`).

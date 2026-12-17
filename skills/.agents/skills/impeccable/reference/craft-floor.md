# Craft floor

Read before any UI edit. A pinned brief or the existing design overrides any line here except the bans. Build without announcing the checklist.

## Check on the render

Run all checks in one look at the result, fix everything that look shows, then look again.

| Check | Pass when |
|---|---|
| Contrast | Body text 4.5:1, large text 3:1. Secondary text on a colored surface is tinted from that hue, never plain gray |
| Depth | Shadows have an offset and a soft blur. A zero-offset colored glow is decoration |
| Spacing | Tight inside groups, generous between them, more space above a heading than below. Read real values |
| Type | Body measure 65 to 75 characters, obvious size and weight steps, real copy fits at every size |
| Alignment | Vertical and horizontal alignment is right by eye, not only by numbers. Icons sit on the text center line |
| Radius | One radius scale. Nested corners use outer radius minus padding |
| States | Hover, focus, active, disabled, loading, error and empty exist, with real content and working controls |
| Unstyled defaults | Focus rings, selection, scrollbars, caret and tabular numerals follow the palette |
| Copy | The product's own words. Buttons name their action. Errors name the problem and the fix |
| Coverage | Every brief requirement is present and findable in seconds |

## Bans

- Gradient text.
- An eyebrow label above a heading.
- A colored bar down one side of a rounded box. Use a full border, a tint or an icon.
- Nested cards.
- Emoji or unicode glyphs standing in for icons. Use one icon set with one stroke weight.

## Avoid unless the brief asks

- Same-size cards of icon, heading and text as the whole page structure.
- The hero metric template: big number, small label, accent.
- Section numbers (01, 02, 03) when the order carries no meaning.
- A modal for a task that needs no interruption.
- Glass and blur as decoration.
- Hard offset shadows outside a real neobrutalist look.
- Sparklines, rings and soft rounded boxes standing in for content.
- Monospace as a costume for "technical".
- Light or dark theme picked by category. Pick it from where and when people use it, and support auto-detect when the platform allows.

With every check green, spend the effort on the committed look. When torn between safe and committed, commit.

# Motion

Motion explains state, relation and feedback. The user wants it neat and fast. Rules apply to any runtime (web, Lua shell, Qt). CSS names are web only.

## Find the job

Animate only where motion:

- confirms an action
- shows where something came from or went (open, dismiss, swap workspace)
- keeps continuity through a layout change
- marks one moment worth attention

Things should never just pop into view when they open from somewhere. Do not animate a static area because it exists.

## Timing

| Duration | Use |
|---|---|
| 100 to 150 ms | press feedback, hover |
| 150 to 250 ms | routine state change, toggles, menus |
| 250 to 400 ms | panels, overlays, view changes |
| 500 to 800 ms | one deliberate focal entrance, rare |

Exit faster than entry. Use a strong ease-out, for example `cubic-bezier(0.16, 1, 0.3, 1)`. No bounce or elastic by reflex. Long feedback reads as lag.

Direction follows space: a dismissed item slides toward where it goes, a workspace swap moves along the axis the workspaces sit on.

## Interruption

- Spam the trigger. A repeated click mid-animation must retarget from the current value, never jump, restart or stutter.
- Expand and collapse use the same curve both ways.
- Animate transform and opacity first. Avoid animating width, height and margins. Use FLIP or a clip or mask instead.
- Blur, shadow and mask are allowed when they stay smooth on the target machine. Bound them to small regions.

## Hover

The hovered element stays still and a child moves, so the pointer target never slides away. Delay optional previews on enter only.

## Lists

Stagger siblings only when a list appears as a list. Cap the total delay at about 200 ms.

## Accessibility

Respect reduced motion: cut movement, keep opacity and color changes that carry meaning. Stop loops when hidden or offscreen.

## Verify

Record or step through each entry and exit, at normal speed and with repeated clicks. One screenshot cannot prove motion. Mock options for a motion choice in the HTML preview, side by side, looping, so the user can compare.

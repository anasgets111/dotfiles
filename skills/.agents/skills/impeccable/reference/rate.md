# Rate a design

Score what ships, from a screenshot or the running UI. Read the code only to explain a score.

## Scores

Score each aspect from 0 to 10. A 9 means you would ship it with pride. A 10 is rare. Most first drafts land at 5 to 7. Be honest: "I bet it is still 6/10" is the user's usual reply to an inflated score.

| Aspect | What a 9 looks like |
|---|---|
| Hierarchy | Squint test passes: primary, secondary and groups read in order |
| Layout and spacing | One spacing scale, tight groups, generous separation, aligned edges |
| Typography | Clear role scale, steady weights, good measure, no overflow |
| Color | Palette from the brand or theme, semantic states, contrast passes |
| Motion | Fast, purposeful, interruptible, no stutter on repeated clicks |
| UX clarity | First action obvious in 5 seconds, labels name actions, states visible |
| States | Hover, focus, active, disabled, loading, empty, error all designed |
| Identity fit | Looks authored for this product, not a category default |

For each aspect below the bar, name the fixes that earn the next point: `F3, F7 -> 8`.

## Checks behind the score

Cognitive load. Fail an item when it is false, then count:

- one primary task per screen, no competing elements
- groups of 4 or fewer, related items grouped by proximity
- 4 or fewer visible choices at any decision point
- no need to remember data from a previous screen
- detail hidden until needed

0 to 1 failures is fine. 2 to 3 needs work. 4 or more caps UX clarity at 5.

Usability heuristics to walk through:

- loading, saved and current location are always visible
- the user's own words, no jargon
- undo, cancel and escape from every state
- same action, same look, everywhere
- prevent errors before showing them
- options are visible and icons have labels, so nothing relies on memory
- shortcuts and bulk actions for power users
- nothing irrelevant on screen
- errors say what broke and how to recover
- help where the question comes up

Personas. Walk the main task as two of these:

| Persona | Needs |
|---|---|
| Power user | Shortcuts, batch actions, no forced steps, skippable animation |
| First-timer | Labeled icons, an obvious first step, a way back |
| Arabic reader | Correct RTL mirroring, aligned mixed Arabic and English text, a clear fallback language |
| Touch or small screen | Large enough targets, nothing clipped |

## Severity

| Level | Meaning |
|---|---|
| P0 | Blocks the task |
| P1 | Causes real confusion, fix before shipping |
| P2 | Annoying, a workaround exists |
| P3 | Polish |

## Report

1. Scores table with the next-point fixes.
2. Findings `F1..Fn`: severity, location, problem, fix. One line each.
3. Two or three things that work and must stay.
4. One question for the user, last.

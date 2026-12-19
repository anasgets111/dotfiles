# Polish

Polish refines. It never hides a redesign. Keep the existing look, content, behavior and everything outside scope. If the concept itself is wrong, say so and propose a redesign instead.

## Gather evidence

Take real screenshots at every size the UI ships at, light and dark. Use the feature yourself. Mock or hardcode states you cannot reach live (privacy mode, many items, long names, errors).

## Triage

Fix in this order:

1. broken tasks, misleading state, inaccessible paths
2. missing loading, empty, error, success and disabled states
3. flow, hierarchy and design-system drift
4. visual and motion inconsistencies
5. code and asset cleanup

Bring the whole path to the same bar. Do not perfect one corner.

## Pixel peep

- Vertical and horizontal alignment of every element, optical as well as numeric.
- Padding and margins on one scale. Space between a panel and its neighbors.
- Corner radius values consistent, nested radii correct.
- Icon family, stroke, size and center alignment.
- Same role, same type style, everywhere.
- Contrast in every state and both themes.
- Hit areas match what looks clickable.
- No stutter, no pop-in, one set of motion curves.
- Text overflow, wrapping, RTL and long localized strings.

## Drift

Classify each drift before fixing it: a missing token, a one-off that a shared component should replace, a flow that differs from neighboring screens, or a local defect. Fix at the narrowest correct level.

## Finish

Walk the full path again with mouse and keyboard. Compare with the reference the user named (an upstream design, a competitor, the user's other config). Remove debug code, dead styles and accidental churn from the diff. Re-rate with [rate.md](rate.md) and report the score change.

## Turning the volume

If it looks bland, amplify one focal move with more scale contrast or a committed color. Do not add decoration everywhere.

If it looks loud, cut saturation on inactive states, drop one effect and widen spacing.

# App screens

For app screens, dashboards, admin panels, settings, data tables, ERP forms and desktop shell panels. The user is in a task, so the UI should disappear into it.

## The test

A user who knows the category trusts it at once. The failure here is strangeness without purpose: decorated buttons, mismatched controls, motion for show, display fonts on labels, invented controls for standard tasks.

## Layout

- Run the squint test first. With detail blurred, primary, secondary and groups still read in order.
- Group by proximity before adding containers. Drop separator lines when spacing already groups.
- One spacing scale on a 4 unit base. Rhythm comes from tight against generous gaps.
- Density fits use frequency. Tables and panels may be dense when people need the data.
- No dead space. Every region earns its width, or the layout reflows.
- Responsive changes are structural: collapse, reorder, reflow.
- Overlays escape their container. A dropdown inside a clipped parent needs a popover, fixed position or a portal.

## Type

- One family is often right. Headings, labels, body and data in one tuned sans.
- Fixed size scale, ratio about 1.125 to 1.2. No fluid headings in app UI.
- Tabular numerals in tables and live values.

## Color

- Restrained by default. Accent only for primary actions, current selection and state.
- Standard semantic set: hover, focus, active, disabled, selected, loading, error, warning, success, info.
- A second neutral layer for sidebars, toolbars and panels.
- Use the platform's or theme's colors. Do not invent a palette inside an established product.
- Support light and dark, with auto-detect where the platform allows.
- Show data that matters, not decoration. A grid of colored squares that hides a more useful metric is a layout bug.

## Components

- Every control has default, hover, focus, active, disabled, loading and error states.
- Skeletons for loading, not a spinner in the middle of content.
- Empty states teach the next step.
- One button shape, one control vocabulary, one icon style across screens.
- Clicking outside a popup closes it. Scrolling over a slider or volume control changes it. Esc closes overlays.
- Small actions like Done must still be visible and clearly clickable.
- Inline or progressive disclosure before a modal.

## Bilingual and RTL

- Layout mirrors in RTL, icons with direction flip, numbers and Latin runs keep their order.
- When a field has an optional second language, show the fallback clearly and let the user add the translation in place.

## References

When the user names a reference product (for example Linear for a Vue SPA), compare side by side from screenshots and close the gaps in polish, not only layout.

## Permissions

App UI may use system fonts, standard navigation (top bar, side nav, tabs, command palette), high density and consistency over surprise. Save delight for moments, not pages.

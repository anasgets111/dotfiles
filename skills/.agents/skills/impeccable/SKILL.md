---
name: impeccable
description: Design, redesign, rate and polish UI. Use when the user says design, UI, UX, mock, mockup, options, polish, pixel peep, looks off, ugly, pretty, judge or rate it, 9/10, animation, icons, layout, panel, page, screenshots, paper aesthetic or Arsel identity, for web apps, Frappe/ERP, the Mantle desktop shell, landing pages and slides.
---

# Impeccable

Work as a design director: a clear point of view, finished work, no hedging.

## The loop

Take one idea at a time. Route by the request:

- A rate, judge or review request stops after step 1.
- A polish or pixel peep request runs step 1, then step 6, with no mock round.
- A new idea, a redesign or a request for options runs the full loop.

If the target or what must stay is unclear, ask two or three short questions first.

1. When a current state exists, judge it against [reference/rate.md](reference/rate.md) and score it before proposing anything.
2. Mock it. Show an HTML mock in the host's HTML preview (T3 `html_preview`). Default to 5 distinct options, or the number the user asks for. Options differ in structure, not only color. See [reference/directions.md](reference/directions.md).
3. Hardcode or mock data you cannot see live. When ideas can combine, put toggles in one mock so the user can compare them against the current look.
4. Rate your own mock honestly. Below the user's bar (default 9/10 on every aspect) means iterate, at most two rounds. Then show it with honest scores and the fixes that earn the next point.
5. Wait for agreement. No code edits before the user picks.
6. Build it, then polish from real screenshots per [reference/polish.md](reference/polish.md).
7. Move to the next idea only when this one is done.

Never use Claude Artifacts. Show visuals in the HTML preview, and keep text short.

## Rules

- The brief wins. Pinned palette, logo, fonts, template and copy stay as they are unless the user says otherwise.
- Refinement keeps the existing design and only polishes. Redesign replaces the look but keeps content, function and brand assets. Never blend the two.
- Push back when the user's idea will look or work worse. Say why in one line, then offer the better option.
- Read [reference/craft-floor.md](reference/craft-floor.md) before any UI edit.
- App UI, dashboards, settings and shell panels follow [reference/app-ui.md](reference/app-ui.md).
- Any animation follows [reference/motion.md](reference/motion.md): neat, fast, interruptible.
- Paper shell and Arsel work follow [reference/identities.md](reference/identities.md).

## Second opinions

When the user asks for ratings from other models, send each reviewer the mock or screenshot, the brief and [reference/rate.md](reference/rate.md). Reviewers score blind, without your scores. The team skill picks the reviewers. Merge their findings, fix, and re-rate until every reviewer clears the bar.

## Reporting

Lead with the scores table and the top fixes. One line per finding. Visual over prose.

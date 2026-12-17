---
name: brief
description: "Status reports, explanations and decisions: answer first, then a table or short bullets. Use when the user says where are we, anything new, explain, why, what's, how does, show me, give me options, report, summary, organized, non verbose, to the point, simple terms, ELI5, visual or html preview, or seems lost. Also use when briefing a delegate whose report the user reads. Not for one-line answers."
---

# Brief

1. Answer first, in one line: the state, verdict or recommendation.
2. Then only what the user needs to act. Pick one form:
   - a table (item, status, effect)
   - up to 6 one-line bullets
   - a rendered page, when there are numbers, comparisons, a flow or more than 6 items
3. List decisions as question, options, recommendation. Write "none" if there are none.
4. Mark anything unverified. Never present a guess as a finding.
5. End with one line on risk or what you skipped, if any.
6. Budget: 120 words for a status or explanation. Past that, cut detail or render a page.

## Rendered page

If `html_preview` and `html_render` exist, put reports with data, comparisons or mockups in one self-contained HTML file. Prefer charts, diagrams and tables to prose. Reply with 2 to 4 bullets after it. Never use Claude Artifacts. Before showing a report, check its numbers and claims against the data, or have a fresh agent do it.

Keep the page to one screen where it fits: a few big numbers, one chart, a short ranked list. Animated step-by-step scenes beat wordy tables.

## Explain mode

Use it when the user is confused, lost, new to the context, or asks for simple terms.

- Plain words. Gloss any jargon in five words or fewer.
- One diagram or analogy.
- Issue, options, recommendation. Detail only on request.

## Don't

- Recap the question or list everything you did.
- Pad a yes/no question. Answer yes or no plus one reason.
- Put time or effort estimates in plans or reports. Show order, dependencies and gates.
- Write out commands on assumed choices when guiding a setup. Ask for the choices first, and only read on a remote machine until told to act.

## Delegates

Add this line to any brief whose output reaches the user: "Report in brief format: answer first, a table or up to 6 bullets, decisions with a recommendation, mark unverified items." Rewrite a long child report before relaying it.

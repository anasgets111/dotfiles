---
name: brief
description: "Status reports, explanations and decisions: answer first, then a table or bullets. Use when the user says where are we, anything new, explain, why, what's, how does, show me, give me options, report, summary, non verbose, to the point, ELI5, visual or html preview, or seems lost. Also for briefing a delegate whose report the user reads. Not for one-line answers or a bug's cause (use diagnose)."
---

# Brief

1. Answer first, in one line: the state, verdict or recommendation.
2. Then only what the user needs to act. Pick one form:
   - a table (item, status, effect)
   - up to 6 one-line bullets
   - a rendered page, when the page rule in `~/.agents/AGENTS.md` calls for one
3. List decisions as question, options, recommendation. Write "none" if there are none.
4. Mark anything unverified. Never present a guess as a finding.
5. End with one line on risk or what you skipped, if any.

## Rendered page

If `html_preview` and `html_render` exist, make the page one self-contained HTML file. Never use Claude Artifacts. Before showing a report, check its numbers and claims against the data, or have a fresh agent do it.

Keep the page to one screen where it fits: a few big numbers, one chart, a short ranked list.

Show it, don't write it. Pick what fits the content:

- numbers: a chart
- structure or relations: a diagram
- a concept, object or screen: an illustration (inline SVG)
- anything that moves or happens in steps: a short animation that loops or replays, readable with reduced motion

Use an illustration or animation only where it explains better than a table. Never as decoration.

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

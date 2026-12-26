---
name: brief
description: "Status reports, explanations and decisions: answer first, then a table or bullets. Use when the user says where are we, anything new, explain, why, what's, how does, show me, give me options, report, summary, non verbose, to the point, ELI5, visual or html preview, or seems lost. Also for briefing a delegate whose report the user reads. Not for one-line answers."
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

If `html_preview` and `html_render` exist, make the page one self-contained HTML file. Before showing a report, check its numbers and claims against the data, or have a fresh agent do it.

Show it, don't write it. You choose the medium. Ask what the user would want to see move, compare or try, then build that. Ideas, not a fixed list:

- numbers: a chart with its key points labelled, exact values on hover
- a choice: the same scene drawn once per option, side by side
- "it depends": a slider for the unknown, with the answer changing live
- steps, timing or a bug: one scene that plays, with Replay and a way to step through
- a screen: a small mockup with real rows and labels that reacts like the app
- an object or idea: an illustration

The answer, every option and the key facts show before any click, and with reduced motion. Extra detail goes behind a hover or click, not into paragraphs. No decoration. Check in `html_preview` that nothing overlaps or runs off the page.

## Explain mode

Use it when the user is confused, lost, new to the context, or asks for simple terms.

- Plain words. Gloss any jargon in five words or fewer.
- One diagram or analogy.
- Issue, options, recommendation. Detail only on request.

## Don't

- Recap the question or list everything you did.
- Put time or effort estimates in plans or reports. Show order, dependencies and gates.
- Write out commands on assumed choices when guiding a setup. Ask for the choices first, and only read on a remote machine until told to act.

## Delegates

Add this line to any brief whose output reaches the user: "Report in brief format: answer first, a table or up to 6 bullets, decisions with a recommendation, mark unverified items." Rewrite a long child report before relaying it.

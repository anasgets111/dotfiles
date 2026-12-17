---
name: brief
description: Report format for status, explanations, decisions and findings. Use when the user asks for status, "where are we", "anything new", "explain", "what does X do", "what do I need to decide", a summary or report, says they are confused or lost, or asks for simple terms, non verbose, to the point or visual. Also use when briefing a delegate whose report the user will read.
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

If `html_preview` and `html_render` exist, put reports with data, comparisons or mockups in one self-contained HTML file. Prefer charts, diagrams and tables to prose. Reply with 2 to 4 bullets after it. Never use Claude Artifacts unless the user asks.

## Explain mode

Use it when the user is confused, lost, new to the context, or asks for simple terms.

- Plain words. Gloss any jargon in five words or fewer.
- One diagram or analogy.
- Issue, options, recommendation. Detail only on request.

## Don't

- Recap the question or list everything you did.
- Pad a yes/no question. Answer yes or no plus one reason.

## Delegates

Add this line to any brief whose output reaches the user: "Report in brief format: answer first, a table or up to 6 bullets, decisions with a recommendation, mark unverified items." Rewrite a long child report before relaying it.

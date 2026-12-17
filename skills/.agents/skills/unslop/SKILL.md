---
name: unslop
description: Cut AI tells and filler so text reads like a senior engineer wrote it. Use when writing or editing docs, README, PR descriptions, commit messages, code comments, issue text, posts or messages, and when the user says unslop, reword, rewrite this, too long or sounds like AI.
---

# Unslop

Write like a senior systems architect: no AI patterns, nothing extra.

1. Scan for the patterns below and rewrite, keeping the meaning. Prefer bullets and vertical tables.
2. Add voice. Sterile text is as obvious as slop.
   - Be opinionated. Pick the edge-case-correct option instead of listing pros and cons.
   - Be concise. No fluff or repetition, short sentences. Go longer only to trace a complex data flow.
   - Assume competence. Never define basics the reader uses daily.
   - Be specific. Not "this is concerning" but "this runs one query per row inside the loop."
3. Self-audit. Ask what still reads as AI-generated or junior, and fix it.

Code advice (YAGNI, `ponytail:` comments) lives in the `ponytail` skill.

## Content

1. **Puffery.** "robust", "blazing fast", "seamless", "innovative", "enterprise-grade", "testament to", or frameworks named without what each solves. State the metric, constraint or tool.
2. **Superficial -ing phrases.** "highlighting...", "ensuring...", "leveraging...". Delete, or name the mechanism.
3. **Vague attributions.** "Experts believe", "Best practices suggest". Link the RFC or docs, or delete.
4. **Formulaic arcs.** "Despite challenges, X continues to thrive", "The future looks bright". State facts or plans, or cut.

## Language

5. **AI vocabulary.** "additionally", "crucial", "delve", "enduring", "enhance", "fostering", "garner", "interplay", "intricate", "landscape", "pivotal", "showcase", "tapestry", "testament", "underscore", "vibrant", "robust". Use plain words.
6. **Plain words, no filler.** "utilize" or "leverage" is "use", "facilitate" is "help", "numerous" is "many", "in order to" is "to", "due to the fact that" is "because", "in the event that" is "if". Delete "it is important to note that".
7. **Fancy "is".** "serves as", "stands as", "boasts", "features". Say "is" or "has".
8. **"Not just X, but Y."** State the point.
9. **Forced patterns.** Groups of three where the natural count differs. "From X to Y" with no real scale between them; list the parts.
10. **Synonym cycling.** Model, Entity, Object, Record for one thing. Use the codebase's term throughout.

## Style

11. **No em dashes.** End the sentence or use a comma, never parentheses, en dashes or a hyphen standing in.
12. **Colons** go before a list or example, not mid-sentence. "If you're coming from REST: instead of endpoints, you describe queries" needs neither the colon nor the comparison.
13. **Bold** is not for every name or acronym. A bold label and colon that restates the line ("**Speed:** Speed improved") becomes prose. A bold lead-in ending in a period, then new detail, is fine.
14. **Formatting.** Sentence-case headings, no decorative emojis, straight quotes.

## Chat tells

15. **Chatbot phrases and sycophancy.** "I hope this helps!", "Let me know if...", "Certainly!", "Great catch! You're absolutely right!", "Found the smoking gun!". Answer with the fix.
16. **Cutoff disclaimers.** "While details of your setup are limited..." Assume a standard environment or ask one direct question.
17. **Hedging.** "could potentially possibly be argued that it might" becomes "may", or the cause.

## Jargon

18. **Abstract metaphor nouns.** substrate, wedge, vector, locus, vantage, nexus, primitive (noun), surface ("API surface"), bedrock, modality, paradigm, gold-plating, harness, scaffolding and ratchet as metaphors, evacuate (moving code), endgame, north star, flywheel. Use the concrete word: "substrate" is "base", "wedge in" is "add", "gold-plating" is "more than the job needs", "evacuate" is "move out".

## Plain speech

19. **Say what it does, not how it feels.** "SQL you can read" names a feeling; "`.toSQL()` returns the exact string sent to Postgres" names the mechanism. Write what the reader must do or know. Cut a sentence you can't restate as an instruction, fact or number, or one that fits any project's docs unchanged.
20. **One idea per sentence.** If the reader backtracks, split it or drop clauses.
21. **Active voice.** "queries are validated" becomes "the compiler validates queries". Passive only when the actor is unknown or irrelevant.
22. **Adverbs.** Cut the adverb or use a stronger verb: "runs quickly" becomes "runs in 5ms"; "significantly improves" becomes the measured delta.
23. **First person.** Public posts written for the user (issues, PR bodies, comments) say "I", never "we" or "our".

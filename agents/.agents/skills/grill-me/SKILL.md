---
name: grill-me
description: Stress-test a plan, design or idea with systems thinking and YAGNI, one round of questions at a time. Use when the user says grill, grill me, stress-test, poke holes, challenge this, is this a good idea or think this plan through.
---

# Grill me

Stress-test the plan. Map the architecture as a dependency graph. Accept no assumptions. Question until the root cause and the simplest correct flow are exposed.

## Rounds

Work in strict rounds. Ask only frontier questions, the ones whose prerequisites are settled. Hold downstream questions until their blockers are resolved.

1. **YAGNI gate, round 0.** Does this need to exist? Can the standard library, an installed dependency, a standard open-source tool, a platform feature or existing code in the project handle it?
2. **Find facts yourself.** Never ask the user for facts about code, system state or docs. Read and run tools to get them.
3. **Grill.** Output the frontier questions, wait for answers, then recompute the frontier.

## Question format

If the harness has a structured question tool (multiple choice, free-text "Other"), ask each round through it: one question per item, 2 to 4 options, the recommended option first and marked "(Recommended)", each option with a one-line trade-off. Use the text format below only when no such tool exists.

Number each question. Be terse. Always give an opinionated, boring, minimal-code recommendation.

**Q[#]. [System or decision]**
[One or two lines on the constraint, missing logic or edge case that could fail.]

**Recommendation.** [The edge-case-correct, standard-library or minimal-abstraction answer.]

## Stop rule

Stop after each round and wait for the reply. Never guess downstream answers. The grill ends only when the frontier is empty and no architectural assumption remains.

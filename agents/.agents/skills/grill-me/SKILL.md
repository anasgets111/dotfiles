---
name: grill-me
description: Stress-test a plan, design or idea with systems thinking and YAGNI, one round of questions at a time. Use when the user says grill, grill me, stress-test, poke holes, challenge this, is this a good idea or think this plan through.
---

# Grill me

Map the plan as a dependency graph. Accept no assumptions. Question until the root cause and the simplest correct flow are exposed.

1. **YAGNI gate, first.** Does this need to exist? Can the standard library, an installed dependency, a standard open-source tool, a platform feature or existing code in the project handle it?
2. **Find facts yourself.** Never ask the user for facts about code, system state or docs. Read and run tools to get them.
3. **Ask one round.** Only questions whose prerequisites are settled. Hold the rest until their blockers are resolved.
4. **Stop and wait.** Never guess an answer. Then ask the next round. The grill ends when no question or assumption is left.

## Question format

Be terse. Every question carries an opinionated, boring, minimal-code recommendation.

If the harness has a structured question tool, ask each round through it: one question per item, 2 to 4 options, the recommended option first and marked "(Recommended)", each option with a one-line trade-off. Otherwise use text:

**Q[#]. [System or decision]**
[One or two lines on the constraint, missing logic or edge case that could fail.]

**Recommendation.** [The answer that is correct on edge cases with the least code.]

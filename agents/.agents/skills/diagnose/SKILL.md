---
name: diagnose
description: "Diagnosis loop for hard bugs and performance regressions in any project. Use when the user reports a crash, hang, flicker, wrong output or broken layout, leak, slowdown or regression, or says investigate, debug, diagnose, I suspect, broken, doesn't work, why does X happen or why is X broken. Not for a skill that didn't trigger (use skill-author) or a redesign (use impeccable)."
---

# Diagnose

Stop guessing. Build a loop, hypothesize, measure, fix.

If the project has `docs/development/diagnosing.md` or `.agents/docs/diagnosing.md`, read it first: it lists that project's commands and probes.

## 0. Read and redact
- Place the bug: which layer, which component. Read the project docs and decision records for that area.
- Redact secrets. Quote only the log lines carrying the signal.

## 1. Build a feedback loop
No signal that goes red on this bug, no diagnosis. Cheapest first:

1. A failing unit or integration test at the seam.
2. A headless check or script that hits the code path.
3. The running app or staging site, with its logs.
4. Probes: debug env vars, protocol or network traces, DB queries, state dumps.
5. Only a human can see it: numbered steps for the user, one yes/no question each.

Done when one command reproduces the exact symptom, in seconds, every time.

## 2. Reproduce and minimize
Confirm it is the user's exact symptom. Cut inputs, callers and config one at a time; keep only what the failure needs.

## 3. Hypothesize
Show the user 3 to 5 ranked, falsifiable hypotheses: "If X causes it, changing Y turns it green."

## 4. Instrument
One variable at a time. Tag temporary probes with `[DEBUG]`.

## 5. Fix
Fix the root cause. The minimized repro becomes a permanent test with self-contained fixtures, unless the project's AGENTS.md says otherwise. Watch it fail, fix, watch it pass.

## 6. Cleanup
- [ ] Loop and regression test green.
- [ ] `git diff` adds no `[DEBUG]` probes.
- [ ] Commit message names the confirmed hypothesis.

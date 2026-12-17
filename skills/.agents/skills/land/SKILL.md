---
name: land
description: Land finished work across the user's two machines, Wolverine and Mentalist. Use when the user says land it, ff main, commit and push, cleanup, settle, or close the issues.
---

# Land

## What "land it" allows

Without asking again: review, commit, rebase, fast-forward main, push to every remote, close or comment on the thread's own issues, delete merged worktrees and branches on both machines, settle the thread.

Never, even after "land it":
- merge or close a teammate's PR
- force-push shared history the user hasn't approved
- push after the user said "I'm pushing myself", "hold the merge" or "no edits for now"
- restart the user's running shell or compositor

Stop on a failed check or a conflict.

## Steps

1. Review with one Opus reviewer that uses the advisor. Re-review only after non-trivial fixes.
2. Commit one issue per commit, with `Fixes #N`. Rewrite unpushed history freely.
3. Rebase on the remote, fast-forward main, run the project checks.
4. Push to every remote in `git remote -v`.
5. Close fixed issues GitHub didn't close. Comment on partly done ones. File follow-ups for deferred work.
6. Clean both machines: merged worktrees, branches, screenshots, throwaway shells, stale `target/` dirs. Reach the other machine with `ssh mentalist` or `ssh wolverine`.
7. Tell the other machine's thread to pull and rebase. Name the exact commit if the user tests a swapped build.

Report in brief format: what landed, what you cleaned, what the other machine must do.

## Both machines working

The first to finish pushes. The other pulls, rebases, then pushes. "Pause when safe" means finish the current step, commit to a branch, wait.

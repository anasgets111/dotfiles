---
name: land
description: "Land finished work across Wolverine and Mentalist: commit, push, ff main, close issues, clean worktrees, tell the other machine to pull. Use when the user says land it, ship it, commit and push, push it, merge it, ff main or pull it on the other machine. Cleanup, settle or close the issues alone allow only that step."
---

# Land

## What "land it" allows

Without asking again: review, commit, rebase, fast-forward main, push to the user's own remotes (never an upstream they don't own), close or comment on the thread's own issues, delete this work's merged worktrees and branches on both machines, settle the thread.

Never, even after "land it":
- merge or close a teammate's PR
- force-push shared history the user hasn't approved
- push after the user said "I'm pushing myself", "hold the merge" or "no edits for now"
- restart the user's running shell or compositor

Stop on a failed check or a conflict.

## Steps

1. Review with one reviewer; pick the model per the team skill. Re-review only after non-trivial fixes.
2. Commit one issue per commit: `Fixes #N` when the commit completes the issue, `Refs #N` when it doesn't. Rewrite unpushed history freely.
3. Rebase on the remote, fast-forward main, run the project checks.
4. Push to each of the user's own remotes in `git remote -v`. Skip upstreams and remotes they don't own.
5. Close fixed issues GitHub didn't close. Comment on partly done ones. File follow-ups for deferred work.
6. Clean both machines, only what this work created: merged worktrees with no uncommitted changes, their branches, screenshots, throwaway shells, stale `target/` dirs. Reach the other machine with `ssh mentalist` or `ssh wolverine`.
7. Tell the other machine's thread to pull and rebase. Name the exact commit if the user tests a swapped build.

Report in brief format: what landed, what you cleaned, what the other machine must do.

## Both machines working

The first to finish pushes. The other pulls, rebases, then pushes. "Pause when safe" means finish the current step, commit to a branch, wait.

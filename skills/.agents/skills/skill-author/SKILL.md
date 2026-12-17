---
name: skill-author
description: Write, rewrite or remove the user's agent skills in the Dots repo so Claude, Codex and Gemini all get them. Use when the user says make this a skill, turn this into a skill, rewrite or clean up a skill, or remove a skill.
---

# Skill author

The Dots repo is the one source: `/mnt/Work/1Progs/Dots/skills/.agents/skills/<name>/SKILL.md`. Never write skills anywhere else.

## Write

1. Mine the user's own words for triggers: `rg -i '<topic>' ~/prompt-audit/data/*.jsonl` (field `text`). Put their phrases in the description.
2. Description: what it does and when to use it, with trigger words. At most 400 characters.
3. Body: at most 800 tokens. Move detail to `reference/*.md` and link it from the body.
4. Follow unslop. No Claude-only tool names. Never route output to Claude Artifacts.
5. Add a one-line pointer to the AGENTS.md of each project that needs it: "Use the `<name>` skill for <job>". Pointers make skills fire. Descriptions alone rarely do.

## Test

1. `python3 -I /mnt/Work/1Progs/Dots/skills/tools/skill_lint.py --shared <skill dir>`. Fix every FAIL.
2. `Dots/bin/sync-skills`, then ask a fresh agent of each tool, with no tools allowed, whether `<name>` is in its skill list.
3. For a behaviour skill, run one real prompt with and without it and compare the replies.

## Ship

Commit to Dots with a one-line message and push. The other machine's git hook runs `sync-skills` on pull.

## Remove

Delete the folder, remove its AGENTS.md pointers, run `sync-skills` (it drops dead links), commit, push.

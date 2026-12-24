---
name: skill-author
description: Write, rewrite or remove the user's agent skills in the Dots repo so Claude, Codex and Gemini all get them. Use when the user says make this a skill, add a skill, update the skill, rewrite or clean up a skill, remove a skill, or asks why a skill didn't trigger.
---

# Skill author

The Dots repo is the one source: `/mnt/Work/1Progs/Dots/agents/.agents/skills/<name>/SKILL.md`. Never write skills anywhere else.

## Rule, skill or doc

- AGENTS.md (and CLAUDE.md): standing rules that apply to most turns in that scope. One rule per line. Never state that changes: PR or issue status, dates, "once #N merges", progress logs. Those go in issues, commits or memory.
- Global rules: every agent `agents/.agents/AGENTS.md` (`~/.agents/AGENTS.md`), Claude only `agents/global/CLAUDE.md` (imports the first), Codex only `agents/global/CODEX.md`. Codex has no imports, so `sync-skills` builds `~/.codex/AGENTS.md` from the first and third. Antigravity (Gemini) ignores `~/.agents`, so `sync-skills` links `~/.gemini/AGENTS.md` to the first and the skills into `~/.gemini/config/skills`. Edit in Dots, never the home copies. The commit hook runs `sync-skills`; run it by hand to test before committing.
- Skill: a procedure, checklist or workflow that only some tasks need.
- Reference doc: a long how-to used inside one area. AGENTS.md points to it in one line: "Before X, read `docs/x.md`".

## Write

1. Mine the user's own words for triggers: `rg -i '<topic>' ~/prompt-audit/data/*.jsonl` (field `text`, on Wolverine; rebuild with `~/prompt-audit/extract_prompts.py`). With no data, ask the user for the phrases they type. Put their phrases in the description.
2. Description: what it does and when to use it, with trigger words. At most 400 characters.
3. Body: at most 800 tokens. Move detail to `reference/*.md` and link it from the body.
4. Plain, specific prose. No Claude-only tool names.
5. The description is the trigger. Add a pointer to a project's AGENTS.md ("Use the `<name>` skill for <job>") only when a real prompt there failed to load the skill. Codex sees skill names only, so add a line to `agents/global/CODEX.md`.

## Test

1. `python3 -I /mnt/Work/1Progs/Dots/agents/tools/skill_lint.py --shared <skill dir>`. Fix every FAIL. A body over 800 tokens is a WARN: cut it or move detail to reference files; 2,000 is the hard limit.
2. `/mnt/Work/1Progs/Dots/bin/sync-skills`, then ask a fresh agent of each tool, with no tools allowed, whether `<name>` is in its skill list.
3. For a behaviour skill, run one real prompt with and without it and compare the replies.

## Ship

Commit to Dots with a one-line message. Push when the user asked for this rule (see the push rule in `~/.agents/AGENTS.md`), approves or says land it. The other machine's git hooks (post-merge, post-rewrite) run `sync-skills` on pull, once `bin/sync-skills --install-hooks` has run there.

## Remove

Delete the folder, remove its AGENTS.md pointers and its `agents/global/CODEX.md` line, run `sync-skills` (it drops dead links), commit. Push as above.

## Claude workaround

Claude doesn't read `~/.agents/skills` (anthropics/claude-code#31005), so `sync-skills` links each skill into `~/.claude/skills`. Once it's fixed and Claude lists the skills without the links, remove the Claude target in `bin/sync-skills`, the `~/.claude/skills` links on both machines, any project's own `.claude/skills` link to a skill in `.agents/skills` and this section.

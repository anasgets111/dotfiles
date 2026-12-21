---
name: team
description: "Model routing for delegates, reviews, second opinions and image work in T3 Code: Opus, Mythos, Haiku, Codex Astra, Gemini Neon, Gemini Helium. Use when the user says send a delegate, send agents, send 2, delegate to, ask Opus, Mythos, Astra, Neon or Helium, review with, get opinions, judge or research, when starting delegates, subagents or threads, when a task needs an image, or when a model hits its limit."
---

# Team

A model the user names always wins. These are the only models in use.

| Model | Where | Use for |
|---|---|---|
| Claude Opus | Both machines | The default for implementation, review and coordinating. The fallback whenever another model is low or out |
| Claude Mythos (`claude-mythos-5-2`) | Both machines | Very hard problems, security reviews and audits (the user is approved for security work on Mantle and their company's backend), and ideas for other models to build. Pick it over Fable: same model, more freedom on security |
| Claude Haiku (`claude-haiku-5-5`) | Both machines | Small, well-defined, mechanical work: lookups, routing and trigger tests, classifying or extracting from a list, renames, format checks. Not for judgement, design or multi-step debugging |
| Codex Astra (`gpt-6.3-astra`) | Mentalist only | Big jobs at Mythos size. The most thorough, less coherent: give it a tight brief and a fixed report shape, and check its claims |
| Gemini Neon | Both, through Antigravity | Performance work, cleanups and copywriting. Writes the fastest, simplest perf code and tests it. Say in the brief when float output must stay exact, and have Opus review. Very low limits: save it for those |
| Gemini Helium (`gemini-helium`) | Both, through Antigravity | Small and mid code tasks where tests matter: it writes the most thorough tests and follows the skills best, close to Sonnet on quality and ahead of Haiku. About 2x slower per run than Sonnet, so not for one-line lookups. The perf stand-in when Neon's limits are low |

## Images

Claude can't generate images. When a task needs one (a mockup, icon, illustration or social post), send that step to Astra or Neon and have it save the file in the workspace.

## Limits

Spend whichever subscription has room. When a model is low, out, erroring or missing, switch to Opus without asking and say so in the report. When the Claude limits are out, use Astra. A quota switch is not a new default: never save it as a rule.

From Wolverine, run Astra on the Mentalist environment (`target.environmentId`). It can't see Wolverine-only commits, so ship them there first (a git bundle; push a branch only with the user's OK).

## Rules

- In orchestrator threads, delegate. Keep your own context for coordinating.
- Reviews and audits (landing reviews use one reviewer, per the land skill): when limits allow, run Opus (Mythos for security) and Astra in parallel on the same brief for different opinions. Opus covers breadth and design, Astra tries to break it.
- One delegate per independent issue. When a batch comes back clean, start the next.
- Astra flags unlikely edge cases as blockers. Ask it to rate each finding's likelihood, and before acting on one, drop those that need an odd sequence of human steps or only touch wording.
- Cap Neon and Astra reports at 400 words. Neon's run about twice as long as Opus's.
- Tell every reviewer: real-world bugs first, label anything rare.
- Before posting findings, issue drafts or PR claims, get a Claude check unless one already reviewed this exact text.
- Tell each child which machine it runs on, and give it the brief format line.
- Codex briefs ask for no `rm -rf`, `git reset --hard` or `git worktree remove`. Codex stops for approval on them, so the child lists the paths and the coordinator cleans up.
- Claude's advisor tool runs Mythos outside the user's Claude limits. Call it for important or hard choices, such as an approach, a conflict between sources, or before landing risky work. Skip it for routine steps.

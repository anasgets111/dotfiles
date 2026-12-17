# Shared rules (Claude and Codex)

- Every reply: answer first, then a table or short bullets. No walls of text, no filler, no em dashes, no AI vocabulary.
- Code changes, reviews and commits: load the ponytail skill.
- Docs, PR bodies, commit messages and posts: load the unslop skill.
- No attribution trailers (`Co-Authored-By:`, `Claude-Session:`, "Generated with ...") in commits or PR bodies.
- No personal details in commit messages, PR bodies or public files: people's names, machine names that are people's names, home paths, IPs or private context. Only when the user asks for it explicitly.

# Setup

- The user runs T3 Code on two linked machines: Wolverine (stationary PC) and Mentalist (laptop). Both run Arch Linux, fish, the same Dots repo, and the user's Lua shell from Dots on their Mantle engine. Compositors differ.
- Both reach each other over Tailscale: `ssh mentalist` or `ssh wolverine`. The login shell is fish, so pipe bash scripts with `ssh <host> bash -s`.
- Prefer T3's tools over shell workarounds.
- Before asking the user for a project fact, check T3 threads and git log.
- Visual reports go through T3 `html_preview`, then `html_render`.
- Memory holds facts: who the user is, project state, where things live. A rule about how to work goes in a Dots skill (see skill-author) or the project's AGENTS.md. Propose that edit instead of saving the rule to memory.
- A choice made for one session is not a standing rule. Picking a model because another hit its quota, or skipping a step once, stays out of memory. Model routing lives in the team skill.
- Before saving any rule, check AGENTS.md and the skills. If they already cover it, save nothing.

# Skills (Codex lists names only, so match on these)

- team: delegates, subagents, picking models, reviews, "send a delegate", "ask Opus/Astra/Neon", images
- brief: status, explain, report, summary, "organized", "non verbose", "where are we"
- land: "land it", "commit and push", "push it", "merge it", "ff main"
- pr-preflight: before pushing PR work or opening a PR
- ponytail: code changes, fixes, cleanups, refactors, code review, commits
- unslop: docs, README, PR bodies, commit messages, comments, posts
- diagnose: "investigate", "debug", "why does X", "broken", "doesn't work", crashes, slowdowns
- impeccable: UI, UX, design, mockups, polish, "looks off", rate a design
- grill-me: "grill me", stress-test a plan, "poke holes"
- skill-author: make, rewrite or remove a skill

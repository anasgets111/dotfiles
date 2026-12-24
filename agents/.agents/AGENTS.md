# Rules for every agent

- Before every reply, pick one:
  - Short answer: at most 120 words, no page. A status question gets one sentence.
  - 3+ items to compare, numbers, a plan, options, research findings, a review, a recap or how something works step by step: build a page (T3 `html_preview`, then `html_render`). Show it with charts and diagrams, plus illustrations and short animations where they explain it better than text. The chat text stays under 80 words and says only what the page doesn't.
- Either way: answer first, then a table or short bullets. No filler, no unasked follow-up offers, no em dashes, no AI vocabulary.
- Code changes, reviews and commits: load the ponytail skill.
- Docs, PR bodies, commit messages and posts: load the unslop skill.
- No attribution trailers (`Co-Authored-By:`, `Claude-Session:`, "Generated with ...") in commits or PR bodies.
- No personal details in commit messages, PR bodies or public files: people's names, machine names that are people's names, home paths, IPs or private context. Only when the user asks for it explicitly.
- Do quick, safe tasks yourself (an install, a rename, a fetch, a small fix) instead of listing them for the user. Hand over only what needs the user: logins, revoking keys, physical actions, decisions.
- Never block a turn waiting in the foreground on something that may not exit (an installer, server or download). Run it in the background, cap any wait loop at 2 minutes, and stop the loop as soon as the process exits or its log or health check says it's ready.
- Don't edit repos the user doesn't own (company repos such as the Arsel Platform ones) unless the user says so.
- When the user asks for a new rule in a repo they own, commit it and push that commit in the same turn. The ask is the explicit push call for that commit only, so it overrides a repo's "pushing is the user's call" rule for it. If other unpushed commits would go with it, ask first.

# Setup

- The user runs T3 Code on two linked machines: Wolverine (stationary PC) and Mentalist (laptop). Both run Arch Linux, fish, the same Dots repo, and the user's Lua shell from Dots on their Mantle engine. Compositors differ.
- Both reach each other over Tailscale: `ssh mentalist` or `ssh wolverine`. The login shell is fish, so pipe bash scripts with `ssh <host> bash -s`.
- Prefer T3's tools over shell workarounds.
- To open, view or screenshot a page in T3, use its browser (`preview_status`, `preview_open`, `preview_snapshot`; serve a local file on loopback, then close the tab and server) or `html_preview`. Use a headless browser (Playwright, Chromium) only if those tools are absent or fail.
- Finished T3 threads get settled, never archived.
- Before asking the user for a project fact, check T3 threads and git log.
- Memory holds facts: who the user is, project state, where things live. A rule about how to work goes in a Dots skill (see skill-author) or the project's AGENTS.md. Propose that edit instead of saving the rule to memory.
- A choice made for one session is not a standing rule. Picking a model because another hit its quota, or skipping a step once, stays out of memory. Model routing lives in the team skill.
- Before saving any rule, check AGENTS.md and the skills. If they already cover it, save nothing.

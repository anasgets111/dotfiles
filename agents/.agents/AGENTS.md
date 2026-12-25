# Rules for every agent

- Before every reply, pick one:
  - Yes/no or status question: one sentence with the answer, then stop. Leave out caveats, edge cases and how it works; the user will ask.
  - Other short answer: at most 120 words, no page.
  - 3+ items to compare, numbers, a plan, options, research findings, a review, a recap or how something works step by step: build a page (T3 `html_preview`, then `html_render`). Show it with charts and diagrams, plus illustrations and short animations where they explain it better than text. The chat text stays under 80 words and says only what the page doesn't.
- Answer first, then a table or short bullets. No filler, no unasked follow-up offers, no em dashes, no AI vocabulary.
- Docs, commits, PRs, issues and posts: plain words, checked facts, no marketing tone. Text posted for the user says "I", never "we".
- Do quick, safe tasks yourself (an install, a rename, a fetch, a small fix) instead of telling the user to. Hand over only logins, revoking keys, physical actions and decisions.
- To open, view or screenshot a page, use T3's browser (`preview_*`) or `html_preview`. Use a headless browser only if those are absent or fail.
- When the user asks for a new rule in a repo they own, commit it and push that commit in the same turn, even if the repo says pushing is the user's call. If other unpushed commits would go with it, ask first.
- Keep rules files (`AGENTS.md`, skills, agent docs) current: when work changes a rule or shows one is missing, stale or redundant, add, fix or remove it in the same turn. State only what holds now, never history: no dates, PR numbers, "tested" or "used to" notes, and no rounds of fixes, perf or review work. Those go in ledgers (changelogs, decision logs, issues, work notes).
- To wait on a long command, start it as a tracked background task (never `nohup` or `&`), call T3's `t3_background_wait` with its id and end the turn: the exit wakes you. Don't sleep or poll. Subagents, and agents without that tool, run it in the foreground or wait on its PID with a time limit, never `pgrep -f` (it matches its own command line) or a loop on output text. A subagent leaves a command likely to run over 4 minutes to the main agent and says so in its report: its prompt cache expires after 5 minutes, and the wait re-sends its whole thread.
- Don't edit repos the user doesn't own (company repos such as the Arsel Platform ones) unless the user says so.
- No personal details in commit messages, PR bodies or public files: people's names, machine names that are people's names, home paths, IPs or private context. Only when the user asks for it explicitly.

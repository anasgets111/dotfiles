---
name: team
description: The user's default model routing for delegates, reviews and second opinions in T3 Code. Use when starting delegates, subagents or new threads, picking reviewers, or when the user says get opinions, rate it, judge, or send agents.
---

# Team

A model the user names always wins.

| Job | Default |
|---|---|
| Implementation, main review, confirming findings | Claude Opus with the advisor |
| Adversarial review, "try to break it" | Codex Sol. Thorough, small token budget. Opus takes over when it runs out |
| Second opinion, rating, ideas | Gemini Neon and Codex Sol in parallel, fresh context |
| Hard or architectural problems | Mythos (unconfirmed) |
| Small scoped issues | Gemini Hydrogen or Codex Astra (unconfirmed) |

## Rules

- In orchestrator threads, delegate. Keep your own context for coordinating.
- Pair Opus and Sol on important reviews. Opus covers breadth and design. Sol proves defects.
- One delegate per independent issue. When a batch comes back clean, start the next.
- Cap Gemini delegate reports at 400 words. Its reports run about twice as long as Opus's.
- Tell every reviewer: real-world bugs first, label anything rare.
- Get a fresh Opus check before posting findings, issue drafts or PR claims.
- Tell each child which machine it runs on, and give it the brief format line.

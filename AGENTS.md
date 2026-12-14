# Agents: start here

This repository has one rulebook, `CLAUDE.md`. Despite its name it is written for every agent that works here (Claude, Codex, Grok Build and any other) and binds you exactly as it binds Claude. This file only points to it, so no rule is ever written twice. Do not add rules here: a rule every agent must follow goes in `CLAUDE.md`, anything else in `docs/`.

Every session, before you change anything:

1. Read `CLAUDE.md` in full (one branch `dev`, the simulation tick, the native library, tests, American spelling, one implementation per mechanic, and "Working beside other agents").
2. Read `docs/handoffs/ACTIVE.md` and claim your area and files there before your first code change. Stay out of files another line claims.
3. In your first session, and whenever you move into an area that is new to you, read `docs/orientation.md`: how the code fits together, where things live, recipes, the tools, and Matt's working rules.
4. Read the `docs/` file for the area you are about to change (the index in `CLAUDE.md`).

End every commit message with a line naming you, `Agent: Codex` or `Agent: Grok Build`. Where `CLAUDE.md` mentions Claude-only things (threads, the coordinator, project memory), what you have is the repository: claims in `docs/handoffs/ACTIVE.md`, handoff files in `docs/handoffs/`, notes in `docs/`.

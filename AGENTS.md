# Agents: start here

This repository has one rulebook, `CLAUDE.md`. Despite its name it is written for every agent that works here (Claude, Codex, Grok Build and any other) and binds you exactly as it binds Claude. This file only points to it, so no rule is ever written twice. Do not add rules here: a rule every agent must follow goes in `CLAUDE.md`, anything else in `docs/`.

**Your current task is in [`docs/handoffs/assignments.md`](docs/handoffs/assignments.md), under your name.** Matt's coordinator writes it there, or you do, under your standing mandate in that file (Matt, 2026-12-15: fewer constraints where practical). A cloud worker takes an item from its Cloud pool.

Every session, before you change anything:

0. Read `docs/handoffs/assignments.md` for your task and its rules.
1. Read `docs/principles.md` (the design principles every agent follows), then `CLAUDE.md` in full (one branch `dev`, the simulation tick, the native library, tests, American spelling, one implementation per mechanic, and "Working beside other agents").
2. Read `docs/handoffs/ACTIVE.md` and claim your area and files there before your first code change. Stay out of files another line claims.
3. In your first session, and whenever you move into an area that is new to you, read `docs/orientation.md`: how the code fits together, where things live, recipes, the tools, and Matt's working rules.
4. Read the `docs/` file for the area you are about to change (the index in `CLAUDE.md`).

End every commit message with a line naming you, `Agent: Codex` or `Agent: Grok Build` (`Agent: Codex (cloud)` from a cloud container). Where `CLAUDE.md` mentions Claude-only things (threads, the coordinator, project memory), what you have is the repository: claims in `docs/handoffs/ACTIVE.md`, handoff files in `docs/handoffs/`, notes in `docs/`.

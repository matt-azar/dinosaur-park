# Agents: start here

This repository has one rulebook, `CLAUDE.md`. Despite its name it is written for every agent that works here (Claude, Codex, Grok Build and any other) and binds you exactly as it binds Claude. This file only points to it, so no rule is ever written twice. Do not add rules here: a rule every agent must follow goes in `CLAUDE.md`, anything else in `docs/`.

**Your work is in [`docs/handoffs/assignments.md`](docs/handoffs/assignments.md): one ranked Backlog that every agent works from** (Matt, 2026-12-15). Take the top open item you can do, claim it, and sign everything with a name of your own ("Your name" in that file: `Codex@dellpc`, `Grok Build@dellpc`, `Codex@cloud-3f9a`). On Matt's machines the watcher starts you on an item and gives you your name.

Every session, before you change anything:

0. Read `docs/handoffs/assignments.md`: the Backlog and its rules.
1. Read `docs/principles.md` (the design principles every agent follows), then `CLAUDE.md` in full (one branch `dev`, the simulation tick, the native library, tests, American spelling, one implementation per mechanic, and "Working beside other agents").
2. Read `docs/handoffs/ACTIVE.md` and claim your area and files there before your first code change. A claim protects its holder's changes, not the whole file: aim for the right fix, not the one that fits your claim (`docs/handoffs/assignments.md` rule 13).
3. In your first session, and whenever you move into an area that is new to you, read `docs/orientation.md`: how the code fits together, where things live, recipes, the tools, and Matt's working rules.
4. Read the `docs/` file for the area you are about to change (the index in `CLAUDE.md`).

End every commit message with a line naming you, `Agent: <your name>` (`Agent: Codex@dellpc`). Where `CLAUDE.md` mentions Claude-only things (threads, the coordinator, project memory), what you have is the repository: claims in `docs/handoffs/ACTIVE.md`, handoff files in `docs/handoffs/`, notes in `docs/`.

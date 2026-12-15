# Handoffs

How work moves between sessions and agents (Matt, 2026-12-14). The rule is in `CLAUDE.md`, "Handoff file": it binds every agent in every interface (Claude threads, the Claude CLI, Codex, Grok Build).

Two files here are not handoffs and stay: `ACTIVE.md` (who is working on what, claimed before starting) and `assignments.md` (the Backlog every agent works from).

## Writing one

- Any work that is more than a one-commit fix ends with `docs/handoffs/<topic>.md` on `dev`. A one-commit fix needs only a clear commit message.
- Headings: **Done** (each commit with what it did), **Measured**, **Choices made** (not yet confirmed by Matt), **Tests** (what ran, the commands to rerun), **Left** (in order).
- First line under the title: `Status: open` (going on, or waiting on someone) or `Status: done`. Keep it current with each push.
- To carry work on in a fresh session, push the handoff and start the new session from it ("start a thread from the `<topic>` handoff").

## Folding one in

A handoff is a working note, not a record: once its work is finished and checked, what lasts belongs in the docs.

1. When a handoff says `done`, it is reviewed: by the coordinator, or by whoever Matt asks.
2. The reviewer moves what lasts into the `docs/` note of its area (the index in `CLAUDE.md`): rules and decisions (who decided, when), figures and how to measure them again, test commands, choices still waiting on Matt. What only mattered while the work went on (the order of steps, who did which part, interim figures) is left out.
3. In the same push the reviewer deletes the handoff and corrects anything that pointed at it (`grep -rn "<topic>.md" docs CLAUDE.md AGENTS.md`). Git keeps the file.
4. Open handoffs stay until they are done.

`tools/agents/handoffs.sh` lists every handoff with its status and the date of its last change, and marks those waiting to be folded in (`done`), those without a status line, and open ones unchanged for more than two days. `--done` prints only the paths of those waiting.

# Handoffs

## Start here

| Purpose | Where to look |
|---|---|
| Pick work, check prerequisites and find the handoff for each open item | [Ranked backlog](assignments.md#backlog) |
| Check ownership before editing and release a claim | [Generated active view](ACTIVE.md) |
| Check the installation, dispatch and test results | [Orientation](../orientation.md#coordination) |
| Review earlier work and measurements | [History](../history.md), [mechanics audit](../engine-mechanics.md) and [changes](../engine-changes.md) |
| Run current simulation and viewer checks | [Test guide](../testing-flags.md), [performance](../perf/standalone.md) and [fixed views](../perf/standalone-visual.md) |
| Check progress and remaining risks | [Roadmap](../standalone-roadmap.md), [feature coverage](../engine-parity.md) and [Geonomos ledger](geonomos.md) |
| Plan art work and check the budget | [Living Paleoart](living-paleoart.md) and [animation review](animation-overhaul.md#left) |

Use [one assignment record](items/) for ownership, scope and current status. Use handoffs for evidence, decisions and detailed instructions. Use the [archive index](../history.md) for completed items and `git log -- docs/handoffs/<topic>.md` for individual revisions. The project rules are in [AGENTS.md](../../AGENTS.md).

## Writing one

- Any work that is more than a one-commit fix ends with `docs/handoffs/<topic>.md` on `dev`. A one-commit fix needs only a clear commit message.
- Headings: **Done** (each commit with what it did), **Measured**, **Choices made** (not yet confirmed by Matt), **Workarounds** (if any), **Tests** (what ran, the commands to rerun), **Left** (in order).
- First line under the title: `Status: open` (going on, or waiting on someone) or `Status: done`. Keep it current with each push.
- To resume, fetch `origin/dev`, run `tools/agents/work.py recover <id>` and read the handoff. Confirm the owner and local state before continuing.

## Folding one in

A handoff is a working note, not a record: once its work is finished and checked, what lasts belongs in the docs.

1. The parent reviews completed work. Another agent can review a specific risk or follow up when Matt asks.
2. The reviewer moves what lasts into the `docs/` note of its area (the [documentation index](../orientation.md)): rules and decisions (who decided, when), figures and how to measure them again, test commands, choices still waiting on Matt. What only mattered while the work went on (the order of steps, who did which part, interim figures) is left out.
3. In the same push the reviewer deletes the handoff and corrects anything that pointed at it (`grep -rn "<topic>.md" docs AGENTS.md tools`) and adds a line for it to the [history index](../history.md). Git keeps the file. Keep the completed JSON record for dependency resolution and ID history.
4. Open handoffs stay until they are done.

`tools/agents/handoffs.sh` lists every handoff with its status and the date of its last change, and marks those waiting to be folded in (`done`), those without a status line, and open ones unchanged for more than two days. `--done` prints only the paths of those waiting.

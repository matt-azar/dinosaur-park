# Handoffs

## Start here

| Purpose | Where to look |
|---|---|
| Pick work, check prerequisites and find the handoff for each open item | [Ranked backlog](assignments.md#backlog) |
| Check ownership before editing and release a claim | [Active work](ACTIVE.md) |
| Check the installation, dispatch and test results | [Orientation](../orientation.md#builds-and-coordination) |
| Review earlier work by commit | [Parallel review](../perf/parallel-review.md), [test reliability](../perf/test-reliability.md), [route measurements](../perf/route-keys/masks.md) and [test recipes](../testing-flags.md) |
| Run current simulation and viewer checks | [Dinosaur Park test guide](../testing-flags.md) |
| Review shipping simulation decisions | [Saved parks](../concepts/saves.md), [vehicle clearance](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5/docs/testing-flags.md#vehicle-overlap-checks), [guest simulation](../perf/guests.md#guest-views-and-placement-december-16) and [herd formation](../perf/animals.md#forming-herds-after-a-crowded-release) |
| Plan art work, check the budget or continue the hardware review | [Living Paleoart](living-paleoart.md) and [animation overhaul](animation-overhaul.md#left) |

The [December 16 verification](../perf/parallel-review.md#integration-runs-on-december-16) covers the final six cloud items. Their complete handoffs and assignment descriptions are in `449a19bc`. Run `git ls-tree --name-only 449a19bc:docs/handoffs` to list them.

Keep only current work here. Find older notes with `git log -- docs/handoffs/<topic>.md`. Use `git show <deletion-commit>^:docs/handoffs/<topic>.md` to read the last version before it was folded. The project rules are in [CLAUDE.md](../../CLAUDE.md).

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

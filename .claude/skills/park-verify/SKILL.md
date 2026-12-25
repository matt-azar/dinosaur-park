---
name: park-verify
description: Pick and run the smallest check that proves a Dinosaur Park change, and prove a simulation, save or kernel change is deterministic. Use after editing anything under src/, data/, godot/, tests/ or tools/, before every commit and push, when a refactor must not change behavior, when touching saves, RNG, worker jobs or tick order, when a test fails and you need to tell your change from an existing failure, and when writing the Tests section of a handoff.
---

# Verifying a Dinosaur Park change

Two things go wrong here. Agents run the whole suite after every edit, which ties up a shared laptop for a long time and tells them little. Or they run nothing that covers the change and report it as working. Run the one check that covers what changed, keep each run to a couple of minutes, and say plainly what was not verified.

Details and flags: [testing-flags.md](../../../docs/testing-flags.md). Run from the repository root, inside your isolated profile (the `park-playtest` skill has a wrapper).

## Pick the check

Run this after each change:

```sh
tests/changed.py          # the checks for everything that differs from origin/dev
tests/changed.py --list   # what it would run and why
```

It covers the rows below except the ones it names in its notes, runs them side by side in a Debug build and usually ends in under a minute. Unit tests by name: `tests/unit.py thirst picking`. The table is for a single check, or for what the notes leave to you.

| What changed | Run |
| --- | --- |
| `src/core/` | `zig build test-core` |
| Simulation, saves, kernels, shared viewer or UI logic | `zig build test` (or `tools/run.sh test` for ReleaseSafe built outside the checkout) |
| A mechanic with a scenario | The matching script in `tests/` (`economy.sh`, `research.sh`, `visitors.sh`, `construction.sh`, ...) |
| `data/source.json` or generated catalog | `python3 -B data/export.py --check` |
| Embedded models, main model pack | `python3 -B data/models.py rebuild --check`, `tools/models.sh --check` |
| Keys or bindings | `tests/unit.py "input diff"` (about two minutes) |
| Animal behavior | Its unit tests and one short reserve run or `tools/film.sh` to see that it works. No balance run unless Matt asks ([balance runs](../../../docs/balance-runs.md)) |
| Any interface view | `zig build test-uidiff` |
| Godot frontend (`godot/`, `src/godot.zig`, `src/godot/`) | `tests/godot_host.sh`, and `tests/godot_shader_warm.sh` for materials or shaders |
| Assignment records | `tools/agents/status.sh --check-claims` |
| `tools/agents/` | `python3 -B -m unittest discover -s tools/agents` |
| Build or packaging | The [clean source build](../../../docs/standalone-build.md) |
| Documentation only | Check each changed link resolves and each quoted command exists |
| Before closing a multi-commit item | `tests/run_all.sh -q` once (about 6 minutes on 4 cores after a source change) |

Always run `zig fmt --check` on the Zig files you changed.

On a shared `dellpc` every check waits for [its turn](../../../docs/handoffs/assignments.md#one-heavy-job-at-a-time), as one heavy job runs at a time. Put `tools/turn.sh` before a bare `zig build`. Give the full suite a per-clone on-disk `TMPDIR`. Runs on `mjapc` wait for Matt.

Visible work is not verified by a passing test: look at it (the `park-playtest` skill). Frame rate is not verified by a software renderer (the `park-benchmark` skill).

## Prove behavior did not change

The same seed and input must give the same game at any thread count and across a restart. For a refactor of the simulation, kernels or saves, compare checkpoint bytes:

```sh
out=$(mktemp -d)
tools/run.sh new 12345 128 --mode sandbox --save "$out/start.save"
tools/run.sh run "$out/start.save" 900 --threads 1 --save "$out/one.save"
tools/run.sh run "$out/start.save" 450 --threads 4 --save "$out/half.save"
tools/run.sh run "$out/half.save" 450 --threads 4 --save "$out/four.save"
cmp "$out/one.save" "$out/four.save" && tools/run.sh verify "$out/four.save"
```

- **Refactor:** produce `one.save` at the commit before your change (`tools/agents/copies.py get NAME --from COMMIT`, then `done NAME`, or `git stash`) and at your change, with the same seed, mode, commands and ticks. The bytes must match.
- **Deliberate rule change:** the bytes will differ. Record the first expected difference and why in the handoff, and still pass the thread and restart comparison above on the new code.
- **New persistent state:** it must be saved, restored and validated, or the restart half of the comparison fails. That failure is the test doing its job.
- A mismatch between one and four threads means a job merges in an unstable order or reads a shared stream. A mismatch only across the restart means state that is not in the save.

Before editing `src/kernels/rng.zig`, the Zig version or how builds expose `park`, flag it to Matt and record versions and results in the [integration ledger](../../../docs/handoffs/geonomos.md).

## When a check fails

1. Reproduce it on a clean `origin/dev` before deciding it is yours. An unrelated failure does not widen your scope.
2. If it fails there too, it is a shared failure: one record with `tools/agents/work.py new --id failure-<16 lowercase commit hex digits>-<test>` and the exact command and input. The first successful push owns the investigation.
3. Fix the cause. Do not clamp, skip or default a value that should never be wrong so the test goes quiet, and do not loosen an assertion to pass.

## Report

In the handoff's **Tests** section and your final message: each command that ran, its outcome (with the failing output if any), what differed, and what was not verified (platforms, GPU, modes, first person). "All checks pass" without the commands is not a report.

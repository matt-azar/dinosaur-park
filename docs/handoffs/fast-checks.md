# Faster checks and shared balance runs

Status: done

Matt, December 22, 2026: "Do all 5", points 1 and 3 of the coordinator's list. Item-238.

## Done

- `tests/engine.sh` compiles the unit tests and the simulator side by side, then shares the scenarios over the cores. A part that leaves no result counts as failed.
- `tests/unit.py` runs the Zig unit tests in several processes over the pipe `zig build` itself uses. Words pick tests by name.
- `tests/changed.py` picks and runs the checks for the files that changed.
- The input diff is eight tests instead of one, and reads its checkpoint once a run instead of once a case.
- `tests/research.sh` and `tests/year.sh` joined the suite. The research scenario expected two events one tick later than they come. It was already so at `6956e43e`, the oldest commit in a cloud clone, so the test was stale.
- `tools/balance/reserve.py` compares two versions of the reserve and stores results. See [balance runs](../balance-runs.md).

## Measured

4-core cloud machine.

| | Time |
| --- | --- |
| Suite after a source change | 5 min 50 s. Before, the same steps in a row come to about 9 minutes (parts timed separately, not one run) |
| of which compiling the unit tests, optimized, on one core | about 5 min 20 s |
| Suite, source unchanged | 28 s |
| `tests/changed.py` for one file in dinosaurs, HUD, weather | 41 s, 22 s, 50 s |
| `tests/unit.py thirst` after an edit | about 10 s |

## Choices made

- The full suite keeps the optimized ReleaseSafe build it had. A Debug build compiles in seconds but its tests need about 15 minutes of processor time, so on 4 cores it is not much faster.
- `tests/changed.py` leaves the input diff out unless keys, the player or its fixtures changed, and says so.

## Tests

- `tests/run_all.sh`: ENGINE PASS, 1,493 of 1,493 unit tests.
- A failing unit test and a failing scenario each make `tests/unit.py` and `tests/changed.py` fail.
- Balance: `--same` and 400 random splits for false alarms, `c7406c11^` against `c7406c11` (item-232) for a real change.

- After the review: `tests/run_all.sh -q` ENGINE PASS, `tests/godot_host.sh --g2a-only` G2A PASS (3,000 cases, Debug host, headless). A deliberate failure, crash and leak in a skipped test each fail `tests/unit.py`. A suite stopped halfway leaves nothing running.

## Review

An independent read-only subagent reviewed `5239802c`. Fixed: G2a in `tests/godot_host.sh` read the old single input diff table, test programs could be replaced by another clone's build halfway, an interrupted suite left its build running, leaks in skipped tests passed, `tests/changed.py` missed or failed on some files, and the balance store ignored how results are measured. It found no suite check lost and no failure reported as a pass otherwise.

Its second look at `147f4966` found the defects resolved and a few small leftovers, fixed in the next commit and tested by the author (suite passed, an interrupted suite leaves nothing behind).

## Left

- `PROGRAMS` in `tests/unit.py` must name any test program added to `build.zig`.

- `tests/unit.py` speaks the test protocol of Zig 0.17.1. Check it when the Zig version changes.
- Not run on `dellpc` or `mjapc`.

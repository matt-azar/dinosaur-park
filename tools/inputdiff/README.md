# Key comparison with Godot 0.3.1

Every key in every player state should do what it did in 0.3.1. A feature
list can't show a key that reaches the wrong handler, so this check presses
the keys in both games and compares what changed.

## How it works

1. `record.gd` runs inside 0.3.1. For each state in `STATES` and each key in
   `KEYS` it resets the park view, enters the state, presses the key through
   `Input.parse_input_event` (the whole input pipeline), waits a few frames and
   writes which fields changed: view, first or third person, open window,
   build tool, speed, minimap, interface, stats, stance, construction spending
   and the message shown. Adviser cards and finished objectives are left out
   because they come from the park's clock.
2. `godot.py` copies the 0.3.1 project to a scratch folder, adds the recorder
   and writes `tests/fixtures/inputdiff/godot-0.3.1.tsv`.
3. `src/integration/input_diff_test.zig` does the same on the engine,
   headless, with the same states and keys, and compares. How the engine
   enters each state is in `src/integration/inputdiff_states.zig`, which the
   Godot host's `--inputdiff` gate (G2a) uses too, so both tables match line
   for line. It runs in
   `zig build test` (so in `tests/run_all.sh`) and alone as
   `zig build test-inputdiff` (about two minutes). The states are
   shared out over eight tests, so `tests/unit.py "input diff"` runs them side
   by side. Each writes its own table, `.zig-cache/inputdiff/zig-1.tsv` to
   `zig-8.tsv`.

A case passes when the same fields changed to the same values and both games
did or did not show a message. Different wording is counted, not failed.

## When it fails

- `DIFF`: a key does something different. It is a bug unless Matt approved the
  difference. Fix it. If it can't be fixed in the same push, add a line to
  `known.tsv` that says what is wrong.
- `FIXED`: a `known.tsv` line no longer differs. Remove the line.
- `STALE`: a `known.tsv` line names a case that is no longer recorded.

`accepted.tsv` holds differences Matt approved, each naming its line in
`docs/engine-changes.md`. Nothing goes there without his say. Lines in
`known.tsv` that start with "Ask Matt" are waiting on him.

## Recording 0.3.1 again

```
git worktree add ../godot031 0ac406c5     # shipping/godot, 0.3.1
(cd ../godot031 && tools/setup.sh)          # Godot 4.7 and the import, once
tools/inputdiff/godot.py ../godot031                        # every state, about 10 minutes
tools/inputdiff/godot.py ../godot031 --state walk,swim      # only these states
tools/inputdiff/godot.py ../godot031 --state walk --again   # mark lines that changed UNSTABLE
```

0.3.1 runs its cases one after another in a live park, so a guest walking past
can change a result. Record twice with `--again`: lines that differ between
the two recordings become `UNSTABLE` and the test skips them. A state 0.3.1
could not enter is written `FAILED` and skipped too.

## Adding a state or a key

Add it to `STATES` (or the run's list) or `KEYS` in `record.gd`, to the run's
list in `src/integration/inputdiff_states.zig` (and `enter` there) or `keys` in
the Zig test, and to `STATES` in `godot/scripts/host_checks.gd`, with the same
name, then record that state. The fields each
side reports are in `_snap` (GDScript) and `snap` (Zig): add a field to both.

## Runs and states

`RUNS` in `godot.py` is one 0.3.1 start per mode, `STATES` and friends in
`record.gd` name the states of each. 3,000 recorded cases (50 states x 59 keys + SETUP):

| run (`--mode`) | 0.3.1 flags | states | rows |
| --- | --- | --- | --- |
| `park` | `--demo` | 25 (23 + `desk`, `deck`) | 1,500 |
| `reserve` | `--reserve` | 9 `reserve.*` | 540 |
| `survival` | `--reserve --camp` | 7 `survival.*` (hut, fire, stocked pack) | 420 |
| `mission_summit` | `--mission=summit` | 6 `mission.summit.*` | 360 |
| `mission_rex` | `--mission=rex` | 3 `mission.rex.*` (view `animal`) | 180 |

The reserve starts empty: a stocked island put a pack of Quetzalcoatlus on the
player. Missions clear the summit's wildlife for the same reason. Not stageable:
the bus (0.3.1's `--demo` has no route, the Zig park no bus) and the balloon (no
balloon ride in either park), so they stay unrecorded. Add the state to
`record.gd`, `inputdiff_states.zig` and `host_checks.gd` together, in the same order.

The engine runs each mode as 0.3.1 did: the reserve is a new empty reserve
(seed 12345, 128 cells), the camp is a survival island with a cabin
(`camp_cabin`, 0.3.1's hut) and a lit fire put up by the owner, who is left
beside the fire with 14 wood, 3 raw and 2 cooked meat, the axe in hand and
0.3.1's needs. The pack starts at 40 wood (`wood_max`) to build them: 0.3.1
started from 60, which the engine's pack refuses on reload (`OverloadedPack`).
The missions are begun from their briefing, as Begin does.

`godot.py` needs an exported 0.3.1 tree without `.git` to take `--allow-archive`.
Record with `TMPDIR=/tmp/...` to keep the scratch copy off `/home`.

## Next

Simulation comparisons (money, guests, animals over game-days) should follow the
same pattern: a 0.3.1 recorder writing a fixture and an engine test reading it,
comparing ranges rather than exact values. Mouse buttons and held keys are not
compared yet.

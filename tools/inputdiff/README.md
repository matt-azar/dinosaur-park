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
   headless, with the same states and keys, and compares. It runs in
   `zig build test` (so in `tests/run_all.sh`) and alone as
   `zig build test-inputdiff` (about two minutes). Its own table is written to
   `.zig-cache/inputdiff/zig.tsv`.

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

Add it to `STATES` or `KEYS` in `record.gd` and to `park_states` or `keys` in
the Zig test, with the same name, then record that state. The fields each
side reports are in `_snap` (GDScript) and `snap` (Zig): add a field to both.

## Next

Reserve, survival and missions get their own runs in `RUNS` (`godot.py`) with
their own state prefixes. Simulation comparisons (money, guests, animals over
game-days) should follow the same pattern: a 0.3.1 recorder writing a fixture
and an engine test reading it, comparing ranges rather than exact values.

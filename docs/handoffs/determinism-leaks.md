# Determinism: seats and thread runs

Status: done

Two leaks from codex-3 (`docs/handoffs/living-paleoart.md` Left item 5): `threadguests` disagreed under a full suite, and `Seating.assign` salted its empty-vehicle tie with the lead guest's instance id.

## Done

- `13d35b4` Seat parties by the guest's park number. The empty-vehicle tie and the standing rider's turn use `Visitor._n`.
- `917abc9` Indoor dwell and the campfire circle use `Visitor._n` and `Dinosaur.number`.

## Measured

Before, ReleaseFast in `bin/`, headless, `--fixed-fps 60 --showcase --crowd=1500 --ticks=2000 --rowsum`. One run at `--threads=1` and one at `--threads=8`, while Codex's quick tier was also running. The two lines matched:

```
TICKS 2000 rows guests=1450 e8aeb430 animals=-2738680b5f3fb50b dinos=30 stock=25 money=1345071
```

After the salt change, the same command (ReleaseFast, and the checked library the suite uses) prints the same line at one and eight threads:

```
TICKS 2000 rows guests=1446 d2b59e8 animals=65cf97b50ccb91ea dinos=30 stock=25 money=1343895
```

Seats and indoor time changed the run: four fewer guests still in the park, and $1,176 less money. Saves still load (`savetest` and `stagedsave`, four times each).

`threadreserve` has no before line from this session. After the circle change it matched at one and eight threads on every run:

```
TICKS 2000 rows guests=0 208ccbee animals=7626d73a86c4205e dinos=376 stock=1040 money=250000
```

codex-3's failing pair (older tree) was guests `20ab3fcf` vs `e68528da`, money 1344557 vs 1345464, and both matched when that test ran alone. On this tree, before the fix, one pair under light load already matched, so the old disagreement was not reproduced in that pair. The row kernels were read against `docs/perf/threads.md`: no chunk writes a row another chunk of the same job writes. Guest followers read leaders written by the earlier pass. `dinoShy` still reads `d_was`. What does move under load is an absolute instance id used as a salt. The engine's worker pool can allocate while the main thread creates guests, so the id, and any choice taken from it, changes from run to run. A comparison of two ids ("made first") does not.

After the fix, under load (the other three tests of the same run, plus four `yes` processes): `threadguests` 0 disagreements in 5 pairs (1 ReleaseFast, 4 checked), `threadreserve` 0 in 4 checked pairs. Every pair printed the after line above.

## Choices made

- The seat salt is `lead._n % 9973`. `_n` is the park guest number (`Game.next_visitor_number`, saved on the park). Before `setup` it is the row id; a guest is not seated before `setup`. The row id is reused, so it is the wrong key once `setup` has run.
- The aisle turn (`id % 7`) uses `_n` too. It is drawing only (the rider mesh, not a row field).
- Indoor dwell (`InteriorGuests._own`) uses `_n`. The body is still stored by instance id: that dictionary is an identity map, and nothing iterates it into a different result.
- A dinosaur circles a campfire by `number`, which `setup` stores and the save already keeps. Showcase `threadguests` has no campfire siege. `threadreserve`'s after line is above; there is no before line, so a move there would not have been seen. The two thread counts agree.
- `seed_guests` still places the `--crowd` parties with the global `randi()`. The headless seed is 12345 and the call count before frame 5 did not move between the two thread counts above. Left as a hazard, not changed: moving it would place every crowd differently.
- Not changed, and why: dictionary keys and cache fingerprints (`Seating.key`, `Vehicle._show_aboard`'s staff key, `places`, thoughts, eye slots) are identity within one run. `Drive`'s deadlock yield compares instance ids, which is creation order of those two vehicles, not an absolute salt. `BusLines.Line.id` is the depot's instance id so a plan still names the line after a rebuild in the same session; it is not written into a row. `Speech.staff_lines` picks a line of dialogue from an instance id; that is not in the checksum.

## Tests

- Import: `godot --headless --path . --import`, no script errors.
- Quick tier: `tools/test/run_all.sh -q -j 4`, 17 of 17 passed (1 min 45 s). `interiortest` and `savetest` are in that tier.
- `-k 'threadguests|rowsum|savetest'` four times on the checked library, beside four `yes` processes. Each run also started `stagedsave` (its flags contain `savetest`) and `threadreserve` (its flags contain `rowsum`). 4 of 4 passed every time: `threadguests`, `threadreserve`, `savetest`, `stagedsave`. One more `threadguests` on ReleaseFast (`NO_BUILD=1 FAST=1`) passed. 0 disagreements.
- Full suite: `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4`, 117 of 117 passed in 10 min 14 s. `threadguests`, `threadreserve`, `savetest`, `seattest` and `interiortest` are in that run.

## Left

- `seed_guests` still places the `--crowd` parties with the global `randi()`. It did not move between thread counts here. Give it a stream of its own if a later run shows the global RNG's call count changing (`randf()` in dinosaur drawing, and crew rolls in the balloon, the helicopter and the medic).

# Determinism: seats and thread runs

Status: open

Two leaks from codex-3 (`docs/handoffs/living-paleoart.md` Left item 5): `threadguests` disagreed under a full suite, and `Seating.assign` salted its empty-vehicle tie with the lead guest's instance id.

## Done

- Seat blocks, the standing turn in a vehicle, how long a guest stays indoors, and which way a dinosaur circles a campfire now key off a saved number (`Visitor._n`, `Dinosaur.number`) instead of `Object.get_instance_id()`.

## Measured

Before, ReleaseFast in `bin/`, headless, `--fixed-fps 60 --showcase --crowd=1500 --ticks=2000 --rowsum`, one run at `--threads=1` and one at `--threads=8` while Codex's quick tier was also running. The two lines matched:

```
TICKS 2000 rows guests=1450 e8aeb430 animals=-2738680b5f3fb50b dinos=30 stock=25 money=1345071
```

codex-3's failing pair (older tree) was guests `20ab3fcf` vs `e68528da`, money 1344557 vs 1345464. This tree's idle-under-light-load pair did not reproduce that. The row kernels were read against `docs/perf/threads.md`: no chunk writes a row another chunk of the same job writes. Guest followers read leaders written by the earlier pass. `dinoShy` still reads `d_was`. The load-shaped leak that remains in GDScript is an absolute instance id used as a salt: the engine's worker pool can allocate while the main thread creates guests, so the id, and any choice taken from it, moves from run to run. A comparison of two ids ("made first") does not.

After lines go here once the suite's checksum is taken again.

## Choices made

- The seat salt is `lead._n % 9973`. `_n` is the park guest number (`Game.next_visitor_number`, saved on the park). Before `setup` it is the row id; a guest is not seated before `setup`. The row id is reused, so it is the wrong key once `setup` has run.
- The aisle turn (`id % 7`) uses `_n` too. It is drawing only (the rider mesh, not a row field).
- Indoor dwell (`InteriorGuests._own`) uses `_n`. The body is still stored by instance id: that dictionary is an identity map, and nothing iterates it into a different result.
- A dinosaur circles a campfire by `number`, which `setup` stores and the save already keeps. Showcase `threadguests` has no campfire siege; `threadreserve` might. If it does, that checksum moves, and the after line will say so.
- `seed_guests` still places the `--crowd` parties with the global `randi()`. The headless seed is 12345 and the call count before frame 5 did not move between the two thread counts above. Left as a hazard, not changed: moving it would place every crowd differently.
- Not changed, and why: dictionary keys and cache fingerprints (`Seating.key`, `Vehicle._show_aboard`'s staff key, `places`, thoughts, eye slots) are identity within one run. `Drive`'s deadlock yield compares instance ids, which is creation order of those two vehicles, not an absolute salt. `BusLines.Line.id` is the depot's instance id so a plan still names the line after a rebuild in the same session; it is not written into a row. `Speech.staff_lines` picks a line of dialogue from an instance id; that is not in the checksum.

## Tests

- Import: `godot --headless --path . --import`, no script errors.
- Quick tier: `tools/test/run_all.sh -q -j 4`, 17 of 17 passed (1 min 45 s). `interiortest` and `savetest` are in that tier.
- Still to run: `-k 'threadguests|rowsum|savetest'` repeated, then the full suite once under the suite lock.

## Left

- Count how often `threadguests` still disagrees under load after the salt change. If it still does, the next place is the global RNG (`seed_guests`, and `randf()` in dinosaur drawing and a few vehicle crews) changing the call count before a simulated use.
- `seed_guests` should grow a stream of its own if a later run shows the global RNG moving.

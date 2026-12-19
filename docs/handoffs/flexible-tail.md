# Flexible dinosaur tails
Status: done

Claude@cloud-74s9 · Dinosaur Park 0.5.0-dev · December 19, 2026

Matt (2026-12-19): dinosaurs no longer stick for good, but they often waddle backward or crab out of a jam. He suspected the rigid tail. He was right.

## Done

- The simulation no longer lets the tail block a move. `Animals.bodyOf` (src/kernels/animals.zig) keeps the third shape slot but shrinks the tail to its root at the hips (`TAIL_ROOT`, no bend). Trunk and neck still meet fences exactly as before, so no part of the body that blocks can pass a fence.
- The drawn tail curls around fences piece by piece. `Rig.curl` (src/presentation/animation/dino_rig.zig) walks the four tail bones from the hips. Each piece carries on the line of the one before and turns at its joint only as far as it must (up to 0.6 rad, the way it already curls first) to stay clear. `State.fence` holds the neck's turn and then each tail joint's. `pose_apply.Rig.apply` takes four tail turns instead of one at the first bone. Before, the whole fence bend went on the first tail bone, so the tail swung like a stick.
- `park run FILE TICKS --stats` prints a `GAIT` line: ticks walking nose first, angled, sideways, backing, turning on the spot, maneuvers that start by backing away (`retreats`) and, of the off-axis ticks, how many were in a body maneuver (`planned`).

## Measured

Showcase park (`park showcase`, tick 90,226, 30 animals), `park run show.park 54000 --stats`, one hour of game time:

| | before | tail exempt | stiff first third | this change |
|---|---|---|---|---|
| backing ticks | 15,185 | 3,427 | 9,419 | 3,708 |
| sideways ticks | 6,992 | 4,805 | 4,445 | 4,818 |
| off-axis in a maneuver | 22,173 | 8,230 | 13,861 | 8,524 |
| given up (blocked) | 70 | 26 | 25 | 26 |

Nearly every backward or sideways step happens inside the body planner (`body_route.zig`), not in ordinary steering. A stiff tail root of even a third of the tail kept most of the backing, so the whole tail is free.

With the tail free, a one-hinge stiff tail would have overlapped a fence in 1.9% of ticks near fences (3,403 of 181,304). The four-piece curl covers those in the drawing.

## Choices made

- Distant animals (`Input.distant`, past 160 m) get no tail curl. The cost is near animals only, and only when the simulation saw a fence near them (`fence_seen > 1`): one fence gather and up to 36 depth checks.
- The standalone SDL viewer's simple drawing (`residents.zig`) still reads `tail_bend`, which is now always 0. Its tail can show through a fence. The Godot frontend uses the rig.
- `tail_bend` stays in the row and in saves (old saves load, it eases to 0).

## Tests

- `tests/run_all.sh -q`: ENGINE PASS (includes `zig build test`). New: `a tail curls clear of a fence piece by piece` in dino_rig.zig. The tight-pen sauropod, fenced pond and swimmer behavior tests pass.
- The UI comparison (`zig build test-uidiff`) snapshots a simulated park, so animals that move differently change its money, notices and inspector texts. `tools/uidiff/rebaseline.py` rewrote `tests/fixtures/uidiff/known.tsv` (2,352 to 2,339 rows, only state-driven texts and positions; item-161's fixture, rebaselined with its own tool). diff=0, fixed=0 after.
- Reproduce the table with the commands above.

## Left

- The remaining backing and sideways steps come from the neck and trunk in the body planner (`Search.path` tries backward and axis headings; `around` backs out). A cost against walking with the nose away from the direction of travel could cut more.
- Matt (2026-12-19): animals should route through water they can wade, and swimmers through deeper water, so a Deinosuchus or Spinosaurus never has to un-jam on a strip of land beside a pond. Today land routes never enter water (`walkBit` excludes it, regions stop at the shore) and wading and swimming are round-trip errands from one bank (`wild_water.zig`). This is a separate piece of work, see docs/handoffs/water-routing.md.
- Check the curl live in the Godot frontend beside a fence.

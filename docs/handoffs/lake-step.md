# Draw a lake step without holding a frame

Status: done

The coordinator (not Matt) chose to put this on `dev` on 2026-12-22, after the trial below. It continues [the audit's stalls](audit-stalls.md).

## Done

- [lake_step.zig](../../src/presentation/lake_step.zig): when only the lakes moved, a thread works out the ground, meadow, water and minimap from a copy of the map. `Scene.draw` puts the result on screen when it is ready. Any other change waits for the thread and is then drawn at once, as before.
  A park with a fence standing in a lake takes the whole rebuild too, because the fence stands on the surface (`placedKey`).
- `gpu.zig`: sorting chunks and painting the minimap are split from putting them on screen (`sortSegments` and `takeSegments`, `paintMap` and `takeMap`). `Scene.load` uses the same code for both halves.
- `terrain.zig`: a tile follows the lakes when one corner of a cell is under a full lake, or within half a meter above it. Only the cell's average height counted before, which left a puddle's edge (8 triangles on the test island) and some wet-looking ground out of date.
- `src/view.zig` belongs to item-243 while this lands. The edit there is confined to `Scene.load`, `leave`, the start of `draw` and three fields.

## Measured

`dellpc` (GTX 1660 Ti), Huge reserve, High, 1280x720, ReleaseFast, 3 runs each, one step at tick 6300. Before is `ced7a8b9`, after is the same commit with this change.

| | Before | After |
| --- | ---: | ---: |
| Longest frame around the step | 101 to 108 ms | 49 to 59 ms |
| Frame of the step (simulation 42 to 45 ms) | 48 to 55 | 49 to 59 |
| Next frame | 101 to 108 | 8 to 12 |
| Frame that takes the result, 28 frames later | | 19 to 28 |
| Mean of the whole run | 10.59 | 10.56 |

In the cloud, starting the thread takes about 5 ms of the frame and taking the result about 4.

## Choices made

- The new water appears about half a second after the step. A step is 5 cm.
- Trees keep their level of detail through a step. The whole rebuild made each one choose again, so for a few frames after a step the new build can draw up to 33,000 fewer triangles. Resetting them by hand gave the old counts exactly.

## Tests

- Unit test "a lake step redraws its whole bank" compares each step with a cold build. It fails with a narrower `lakeAt`.
- Unit test "a fence in a lake is placed again at each step". The independent review found that such fences stayed at the old level, and that a fence edit in the same frame as a step could go undrawn. Fences, bridges and bollards are part of the key now.
- Trial harness, not committed: over 70 forced steps in a row on Huge, a third with a tree cleared and a third with a second step while the thread ran. Ground, meadow and water equaled a cold build of the live map each time, and Godot's chunks and the minimap a full rebuild.
- Pictures on High: at most 7 of 255 apart on under 1,300 of 518,400 pixels, from the shore fix.
- `tests/changed.py` and `tests/run_all.sh -q` passed. `LAKE_VERIFY` and the chunk and minimap checks passed again on the final code.

## Left

1. The simulation's part of a step, about 45 ms on Huge. The coordinator asked to leave it for now. Copying the map (`Draft.init`) and finding the change (`world_patch.patch`) are the larger parts.
2. Not compiled for the SDL viewer in the cloud, which cannot download SDL.
3. Automatic gates, bridge joins and bollard direction also read paving, which `placedKey` leaves out. It would matter only for a paving edit in the frame of a step that moves no shore, and reserves cannot pave.
4. `Library.resetView` clears every level of detail but `Fixed.mid`, so repeated camera surveys can start with different trees. Seen while tracing the triangle counts, not changed.

# Engine overhead: idle physics and the node count

Status: open (not started: a brief for Grok Build (batch grok-32), written by the coordinator 2026-12-15; Matt stopped the cloud threads at 18:03 UTC to save Claude's tokens)

## Task

From `docs/perf/zig-todo.md`, "Engine side" (Matt, 2026-12-15: make more of the engine our own, and cut what the engine spends). Read that file, `docs/perf/rendering.md` and `docs/principles.md` first.

1. **The idle physics server, about 0.35 ms a frame on screen** (grok-12's probe on `dellpc`: 0 active objects, 0 collision pairs). No script uses physics (checked 2026-12-15: no bodies, areas, ray casts or space queries in `scripts/`). Check the test scenes, `tools/` and the `.tscn` files too, then switch the 3D physics server off at startup (`PhysicsServer3D.set_active(false)` early in `main.gd`, or the project setting; `project.godot` is claimed for you, `main.gd` is shared) and the 2D one if it is also idle. Measure the frame's physics time before and after (`Performance.TIME_PHYSICS_PROCESS` and the `PHYSICS_3D_*` monitors; headless runs still step the server) and check nothing changes: `TICKS` identical, the quick tier and the full suite.
2. **The scene tree, about 0.6 ms left over with about 2,014 nodes, 94 processing.** Rank the node kinds by count and by `_process` on the Medium showcase (`--showcase --preset=1 --crowd=350`), and write the ranking into `zig-todo.md` with what could be drawn through `RenderingServer`, MultiMesh or rows instead. Change nothing in another agent's claimed files: list those as items.
- Claim `project.godot` (physics settings only) and `docs/perf/zig-todo.md`; `main.gd` is shared. Measure on `dellpc` as well (on screen, `./play --benchmark=1` under the GPU lock). Push each passing step.
- Done: this file rewritten to the usual headings with `Status: done`, `zig-todo.md` updated, your claim line out of `ACTIVE.md`.

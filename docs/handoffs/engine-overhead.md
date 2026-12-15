# Idle physics and scene tree counts

Status: done

## Done

- Codex@cloud-35d9 (pool-1, 2026-12-15). Claimed in `b36818e2` and `2debb47a` before the agent naming update. Checked scripts, tools and all six tracked scenes for physics calls, bodies, areas, casts and queries. The game steps movement itself. Sim still sets the engine's fixed tick frequency.
- `ade85ee4` selected Godot's Dummy backends in both dimensions. Added a standalone [engine probe](../../tools/profile/engine_overhead.gd) and [node rankings and follow-ups](../perf/zig-todo.md#scene-tree-on-the-medium-showcase). The game never loads the probe.

## Measured

On the cloud CPU with Godot 4.7.2, three runs each from `2debb47a` with the probe, first with defaults and then with Dummy. Use fresh XDG data, cache and config folders per run. The command in the ranking prints one physics reading per wall second from frame 300. Each triplet is active objects, collision pairs and islands. All six counts stayed zero.

| Reading | Default | Dummy |
|---|---:|---:|
| TIME_PHYSICS_PROCESS, median of sampled monitor values | 179.5 µs (16 samples) | 128 µs (15 samples) |
| Range | 93–945 µs | 32–287 µs |
| COST engine, three run means in ms | 0.35, 0.32, 0.33 | 0.31, 0.31, 0.30 |
| COST guests, median of run means | 1.12 ms | 1.09 ms |
| COST animals, median of run means | 1.20 ms | 1.14 ms |

The physics monitor covers the engine's physics phase, including work outside the solvers. The small engine difference is within run variation. The other systems varied too. No on-screen speedup established.

The showcase had 2,317 nodes including internal children and 33 processing with `--nomeasure`. The extra 58 nodes with `--framecost` were all Sim timing markers. The six instrumented runs each had 2,375 nodes.

## Choices made

- Use the project settings so the title, game and tools start without allocating a real solver. Restore the relevant backend before introducing Godot physics queries or bodies. The imported skeletons have simulator nodes but no active physical bones.
- Rank meshes by nearest scripted ancestor. Keep the profiling tree walk outside the cost window and leave all node ownership unchanged.

## Tests

- Clean `godot --headless --path . --import` and `tools/test/run_all.sh -q -j 4` (17/17).
- `godot --headless --path . --fixed-fps 60 -- --showcase --preset=1 --crowd=350 --ticks=600` produced byte-identical lines before and after. The shared line follows.

```
TICKS 600 browsed=15 dead=0 died=0 habits=3890859106 staff=4,2,1,2,10,10,2,6,1,1 grass=2181.79 gardens=19 manager=Dave/0 money=1040485 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618780 pos=10601.1 needs=410.34 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1533 stock=27
```

- `tools/test/run_all.sh -j 4` on `ade85ee4` passed 122/122 in 11 min 49 s (run.zN729H).

## Left

- On `dellpc`, compare default and Dummy settings with `./play --benchmark=1` under the GPU lock, using isolated, warm user folders and the same window size. Check the earlier 0.35 ms estimate there.

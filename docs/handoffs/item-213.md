# Fixed performance benchmark

Status: done

Claude@cloud-bench, December 21, 2026. Matt asked for a fixed game state to test engine performance changes against, instead of a park that grows with the game. Built as planned with the coordinator: frozen parks, a fixed camera route and time step, and one command that runs two commits back to back. Use: [profiling.md](../profiling.md#fixed-benchmark-two-commits-on-frozen-parks).

## Done

- `2755e15` claim.
- `8599525` frozen parks in `tests/bench/parks` (`small`, `medium`, `huge` `.save.gz`, `.route.json`, `parks.tsv`), `--bench_fixed`, `--bench_route`, `--bench_shot`, `--bench_warm`, `--bench_out` in `godot/scripts/benchmark.gd` (CSV gains GPU, render CPU, Zig sim and draw ms and ticks per frame, appended after the old columns), `--fixed-fps N` in `tools/godot.sh`, `tools/bench/compare.sh` and `compare.py`, `tools/bench/convert.sh`, its `--check` in `tests/engine.sh`, docs.
- This commit: noise marking in the table, the `park-benchmark` skill, this note.

## Measured

Cloud VM, 4 CPUs, llvmpipe under Xvfb, Low, 640 x 360, 1 s a shot, two runs each: dev `8599525` against a throwaway copy with 20 ms of extra work in the Zig frame (`143825b`, never pushed). Full table in project files `bench/2026-12-21-cloud-check.txt`.

| Park | Frame ms A / B | Zig draw ms A / B | Spread of one build's runs | Same simulation |
| --- | --- | --- | --- | --- |
| small | 147.4 / 168.7 | 1.34 / 21.34 | 2.0%, 0.7% | yes, tick 3787 |
| medium | 144.0 / 158.4 | 0.77 / 20.72 | 4.9%, 2.3% | yes, tick 90339 |
| huge | 188.8 / 214.0 | 1.48 / 21.53 | 4.6%, 1.8% | yes, tick 1013 |

Both builds drew 722 frames per park with identical draws and triangles on every shot and ended at the same tick, guests and dinosaurs in all four runs: the frames are the same, only their time differs. The whole comparison took about 45 minutes in the cloud, builds included. Software figures say nothing about GPU speed. Not yet run on `dellpc` or `mjapc`.

## Choices made

- Parks (my pick, unconfirmed): Small = the fixture writer's 1,000-guest park (crowd and guest cost), Medium = today's Showcase (the familiar park), Huge = a 768-cell reserve at full stock, 1,104 dinosaurs and 396 livestock, 900 ticks in (terrain scale and animals). No populated Huge park exists to freeze.
- Gzipped saves (4 MB for all three instead of 27 MB), unpacked per build.
- The Huge route is placed by hand at a herd near the landing: the park's own places put the camera in an empty middle.
- `--fixed-fps 60` instead of a host.gd change: Godot then hands every frame 1/60 s, so the Zig simulation and the Godot side both step identically.
- Each build reads its own tree's frozen parks (falling back to this checkout's), and the route always comes from the running checkout.
- Defaults High, 1280 x 720, two runs alternating A B, B A, one untimed priming run per build and park.

## Workarounds

- `tools/godot.sh` is in item-173's claim. The `--fixed-fps` pass-through is a small independent edit under rule 13.

## Tests

- `tests/run_all.sh -q`: ENGINE PASS (includes `tools/bench/convert.sh --check`).
- `tools/bench/compare.sh --xvfb --quality low --size 640x360 --shot 1 --warm 0.5 --repeat 2 HEAD <slow commit>` as above.

## Left

- First real run on `dellpc` (High, then Ultra): `tools/bench/compare.sh --parks medium origin/dev HEAD` as an A/A check of the spread there.
- Commits before `8599525` cannot be compared with it (no fixed mode).

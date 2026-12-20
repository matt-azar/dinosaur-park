# Godot 0.5.0 frame cost on mjapc

Status: open

Claude@cloud, December 20, 2026. Matt asked (thread "Find why Medium runs slower than 0.3.1") why Medium stayed far slower than 0.3.1, then said yes to the next stage: measure where Godot 0.5.0's own frame time goes on `mjapc` and cut the root costs.

## Done

- Found the cause of the original report. Matt's `[frames] ... model_triangles=` logs come only from the SDL viewer (`src/view.zig` play loop, `src/presentation/dev_console.zig`), which `./play` opened. The Godot frontend had never run on `mjapc`.
- `1d86b29a` `./play` and `dinopark` now open the Godot frontend (`tools/godot.sh`). The viewer is `./view` (`dinopark-view`). Launcher and release tests pass.
- Benchmarks on `mjapc` (figures in [performance audit](../performance-audit.md#medium-on-mjapc-december-20-2026)).

## Measured

`mjapc`: i7-10510U, Intel UHD (CML GT2), Mesa 26.3.1, OpenGL 4.6, Godot 4.7, dev `b04a6890`, Showcase, Medium, six-shot benchmark, 1896 × 1030.

- Godot 0.3.1 (`0ac406c5`): 22.3 fps, 1% low 8.4, mean 44.8 ms of which GPU 43.5 ms, 405 draws, 1.60M triangles. Walk 27.4 fps.
- Godot 0.5.0: 21.1 fps, 1% low 10.9, mean 47.4 ms, 270 draws, 538k triangles. Walk 28.8 fps. At 1541 × 1030 (`--fixed-size`): 24.0 fps, walk 34.0.
- SDL viewer: about 10.9 fps on its own three-view route.

Both Godot versions are GPU-bound on this laptop. Triangles and draws are already a third and two thirds of 0.3.1's, so the remaining cost is per pixel, not geometry.

### Capture on mjapc, December 20, 2026 (00:40 to 00:50 UTC)

Claude on `mjapc`, dev `b04a6890` plus a local copy of the draw CPU and GPU columns (same calls as `85b09cce`), Showcase, `--size 1541x1030 --fixed-size`, temporary XDG folders, one run at a time. Reports: [low](mjapc-godot-frame/low.txt), [medium](mjapc-godot-frame/medium.txt), [medium with `--ground 031`](mjapc-godot-frame/medium-ground031.txt).

| Run | all fps | 1% low | GPU ms | draw CPU ms | overview | sweep | walk |
|---|---|---|---|---|---|---|---|
| Low | 41.2 | 19.8 | 22.7 | 2.9 | 37.2 | 35.2 | 53.4 |
| Medium | 29.5 | 11.1 | 32.2 | 4.1 | 27.7 | 23.4 | 40.0 |
| Medium, ground 031 | 31.6 | 15.1 | 30.0 | 3.9 | 30.0 | 24.6 | 41.8 |

- GPU time is 93 to 95% of every frame. CPU is not the limit.
- Low already passes 30 fps on every shot (worst: sweep 35.2). Medium misses on overview, exhibit, sweep (worst 23.4, GPU 41.5 ms, 655k tris, 343 draws).
- The 0.4.0 ground paint costs about 2 ms GPU on Medium against `--ground 031`.
- Spikes: Medium exhibit max 550 ms (1% low 4.2) and Low exhibit max 294 ms, likely a load or shader compile when the camera reaches the animal. Worth chasing.
- Not measured (no time): grass, two-sided models, shadows, color grade toggles.

## Targets

Matt (2026-12-12, CLAUDE.md of that time): at least 30 fps everywhere on `mjapc` including Low, 60 on mid-range, mainly first person. AGENTS.md today: 30 fps Low goal on `mjapc`, Medium is a comparison preset, High and Ultra measured on `dellpc`. No 0.5.0 Low run on `mjapc` exists yet. Measure Low first.

## Plan

1. **Report the GPU split.** `godot/scripts/benchmark.gd:60` turns on `viewport_set_measure_render_time` but never reports it. Add 0.3.1's `draw CPU / GPU ms` columns (`RenderingServer.viewport_get_measured_render_time_cpu/_gpu`, `get_frame_setup_time_cpu`). Without this every lane test is a guess.
2. **Low and Medium baseline on `mjapc`** at a fixed 1541 × 1030 (`--fixed-size`; the tiling compositor stretches other windows). Use a temporary `XDG_DATA_HOME`: `tools/godot.sh` writes benchmarks and the shader cache into Matt's real `user://` folder.
3. **One lane at a time on Medium**, same route, GPU ms per shot. Candidates, from the [performance audit](../performance-audit.md) and the [render comparison](godot-render-comparison.md):
   - Ground shader: default 0.4.0 Living Paleoart paint against `--ground 031`. The 0.4.0 ground was 8.6 ms of a 34 ms frame on `mjapc` in the viewer.
   - Clutter blades the preset drops are still rasterized and discarded per fragment (audit G3, `zig_ground.gdshader:86`, `:708`).
   - All opaque models draw two-sided (G9, `zig_model.gdshader:3`).
   - Sun shadows on in orbit views past their reach (G8, `host.gd:713`).
   - The `grade.gd` color lookup pass, glow, render scale, water, sky dome, fog.
   - Depth prepass: confirm Godot's opaque prepass runs for `zig_model` and the ground (a `discard` or alpha in the shader disables it).
4. **Fix root costs that keep the look** (prove with matched pictures, `tools/godot.sh --xvfb --shots`). Anything that changes how a preset looks goes to Matt first.

## Rules to keep

- Use subagents for large reads. Device runs on Matt's laptops are allowed, but ask him before taking over his screen. Run one benchmark at a time on a quiet machine.
- `mjapc` checkout is Matt's: read only, nothing committed there.
- 0.3.1 benchmark recipe on `mjapc`: `git worktree add /tmp/dp031 origin/shipping/godot`, `tools/setup.sh --no-import`, `godot --headless --path /tmp/dp031 --import`, `./play --resolution WxH -- --benchmark=1` with temporary XDG folders. Remove the worktree after.

## Tests

`tests/launcher.sh`, `python3 -B tools/standalone/test_release.py`.

## Left

Everything under Plan.

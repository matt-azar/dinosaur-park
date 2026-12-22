# Godot 0.5.0 frame cost on mjapc

Status: open (stalls fixed in the cloud, December 20; GPU items and other hitches handed on)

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

## Stalls and GPU pass, December 20, 2026 (cloud)

Claude@cloud, thread "Cut the Godot 0.5.0 GPU cost on Medium". Matt said yes to cutting root GPU costs and, the same evening, reported "occasional hitches where the screen momentarily freezes". No real GPU was available: everything below was traced in code or measured under xvfb with llvmpipe at 640 × 360, cold caches (`MESA_SHADER_CACHE_DISABLE=true`, fresh XDG folders).

### Fixed

- **Medium exhibit stall (550 ms on mjapc).** Cause: the cover (grass) shader's no-light orbit variant was never compiled by `ShaderWarm`. Cover chunks show only within the clutter distance (70 m), so the exhibit camera was the first to draw one, and the only cover drawn during warm-up was the speck lit by the warm-up lights, a different variant. `godot/scripts/shader_warm.gd` now draws each shadow mode twice, with the warm-up lights on and off, and forces cover, water, far trees and the overlay on in every warm frame (host.gd sets their visibility again each frame, so nothing is saved and put back). Check: with a cold cache no Godot shader is compiled after the warm-up, through all six shots and the walk-mode entry (shader cache file times against a frame log).
- **Lazy model loads.** `wildlife/pterosaur_flight`, `wildlife/vulture`, `environment/goat`, `environment/pig` and the owner were loaded the first frame they came into view (about 155 ms in the cloud for the flier, likely Low's 294 ms exhibit spike). `src/presentation/models.zig` now loads them before the view test, so animals present at park load are loaded under the loading screen. A vulture that first appears mid-game still loads in that frame (no longer tied to the camera).
- **Parts built mid-play.** `warm_all_parts()` ran on the first warm frame, before the park's models finished loading (71 parts were built lazily afterward). It now runs on each warm frame.
- **Ground discard.** The opaque ground (`ground_solid_shader`, `#define SOLID_GROUND`) no longer has a `discard`: the title backdrop triangle is folded to a point in `vertex()` instead. A discard turns off early depth rejection for the costliest shader on the largest surface. Cover keeps its discard (dropped blades). Pixels are identical.

Still in the cloud run: one 360 to 400 ms frame where the exhibit first brings cover and animals into view, with no Godot compile and no time in `host.frame` or `_render_current`, so it is inside the driver's draw (llvmpipe builds code per pipeline state). Check whether it exists on mjapc.

### Found, not fixed (next threads)

1. **Whole-island rebuild on any map change, including ones the game makes itself** (most likely cause of Matt's "occasional hitches"). Every `graph_version` bump runs `Scene.load` (`src/view.zig:866`, `:708`): terrain, scenery, meadow, `uploadStatic`, `uploadMap`, and in Godot `_take_terrain` frees and rebuilds every terrain, cover and water chunk. Callers that are not the player: `wild_trees.advance` (every second; a browsed-to-death tree is cleared after 4 days and replanted after 12, several a game day in a park with browsers), `damageFence`, maintenance `operation_fence.mend`. Each prints a `PARK terrain=...` line, which counts them. item-173 ("Terrain tools keep the frame rate") is making the rebuild per chunk for sculpting; the same per-chunk path should serve these, and a tree change should not rebuild terrain or the meadow at all.
2. **Autosave inside a frame**, once a game day (`src/view.zig:3341`, `filing.zig:48`, `slots.zig:452-568`): serialize, hash, scan every save's header, read back the previous autosave and check its SHA-256, write and fsync, then write and fsync a `.bak`. Fix: take the bytes on the main thread, do the rest on a worker.
3. **Speech decoded on the main thread** each time a line plays (`audio.zig:146`, `library.zig:116-134`), 10 to 60 ms. Decode on a worker or preload.
4. **Ground paint runs twice a frame on Medium.** In the Compatibility renderer a directional light that casts shadows is drawn in an additive pass, so every opaque surface runs its whole `fragment()` twice; Low has no shadows and runs it once. The ground's paint is the costliest fragment work (about 20 noise hashes and 4 or more texture fetches a pixel, `zig_ground.gdshader:326-560`). Root fix: bake the parts that depend only on world xz (drift, meadow, broad, slab, ragged noise) into a map texture once per map, 1 to 2 texels a meter, and fetch it with `textureGrad`. Estimated 4 to 7 ms on mjapc Medium plus the same share of the second pass. Needs matched pictures (`tools/godot.sh --xvfb --shots`). Confirm the two passes first on mjapc (draws roughly double with shadows on).
5. **Dropped grass blades still rasterized** and discarded per fragment (`zig_ground.gdshader:83-87`). A vertex-stage collapse needs one seed per shoot; Godot normalizes `NORMAL`, so the clump anchor Zig stores there is lost. Store a shoot seed in the vertex data (meadow.zig) and collapse in `vertex()`.
6. Pixel count: Low renders at 75% scale, Medium at 87.5%, 1.36 times the pixels at nearly the same cost a pixel. Measure Medium at 75% on mjapc to see how much of the 9.5 ms gap that is.

Sun shadows past their reach (G8) do not apply on Medium: at the overview camera the bottom of the screen is about 94 m deep, inside the 110 m shadow range.

### To check on mjapc

`tools/godot.sh --showcase --size 1541x1030 --fixed-size -- --benchmark=1` with temporary XDG folders, once with an empty `shader_cache` and once warm. Exhibit max should be far below 550 ms (Medium) and 294 ms (Low).

## Left

Items 1 and 2 are done in [hitches.md](../perf/godot.md#hitches) (item-175), item 3 in [speech-decode.md](../godot.md#voices) (item-177). Items 4 to 6 above, and the real-GPU check.

# The stall just before each autosave

Status: done

Claude@cloud-autosave (item-200), December 20, 2026. Matt (19:41 UTC): "The game is still hitching on the autosave ... It happens several seconds prior to the autosave every day." Follows [hitches.md](hitches.md) (item-175), which moved the save's hash and file writing to a worker.

## Done

- **Cause: the fog's sun glow switched off at dusk** (`godot/scripts/host.gd` `_light`). `env.fog_sun_scatter` went from 0.22 to 0.0 once `sun_k < 0.05`, which is 3.5 game seconds before the day ends (tick 7147 of 7200; the autosave comes at 7200). In Godot 4.7 Compatibility that value is a shader specialization (`USE_SUN_SCATTER`, on above 0.001 with a directional light: `drivers/gles3/rasterizer_scene_gles3.cpp`), so every material in view compiled a new variant in one frame. Fix: outdoors it fades to `SUN_SCATTER_FLOOR` (0.002) and never reaches 0. With the sun down the glow adds nothing either way, so the picture does not change. The environment also starts at the floor.
- **States that remain:** outdoors with the sun and the scatter variant, and indoors with the sun hidden (no directional light, so no scatter variant either way). The shader warm-up thread (item-196, "Fix low frame rate after loading a park") was told.
- **Console:** `diagnostics.gd` now counts frames across reports before it calls a frame a hitch. A stall in the first ten frames after a `[frames]` report used to go unprinted, as this one did (8.8 s frame, no `[hitch]` line).

## Measured

Cloud container (4 cores, llvmpipe), Showcase save near the end of day 13, Medium, 640 x 360, `MESA_SHADER_CACHE_DISABLE=true`. Slow frames were found with a temporary per-frame print in `diagnostics.gd`:

| | the frame at dusk (tick 93547-93550) | second dusk in one session |
|---|---|---|
| before | 7.4 to 9.8 s (1.7 s with Mesa's disk cache warm), all outside `_process` ("wait") | no slow frame: Godot keeps the variant for the session |
| after | none over 500 ms | none |

- Simulation ticks across the day boundary (`park run`, ReleaseSafe): worst 4.5 ms, none at day end.
- Autosave's own share of the frame (`--autosave_bench`): Showcase 1.5 to 2.0 ms on the worker path (10 to 35 ms in the frame), a new 768-cell island 7 to 10 ms (60 to 117 ms in the frame). The rest is on the worker.

Not measured on `omarchy` or `dellpc` (`mjapc` is off limits for now). On a real GPU the compile is shorter than under llvmpipe but still a visible freeze, and Matt's driver cache may shorten it after the first time.

## Tests

- `tools/run.sh run SAVE TICKS` with a temporary per-tick timer (not committed).
- `tools/godot.sh --no-build --xvfb --mute --save SAVE --size 640x360 --fixed-size --quality medium --verbose` from a save about 50 ticks before day end, at speed 1 and 4, before and after; `[hitch]` lines and `[frames]` longest frame.
- `... --showcase --benchmark 12 --warmup 1 -- --autosave_bench` on the Showcase and on `park new 7 768`.
- `tests/run_all.sh -q`.

## Left

- Matt said it happened "every day". In the cloud only the first dusk of a session stalled. If he still sees it after the first night, look for another state change at the day's end.
- A separate 1.3 to 1.5 s stall on the Showcase at tick about 94626, 36 ticks after the "rating 4.5" goal. It repeated on three runs and is probably another first-time shader variant. Passed to the shader warm-up thread.
- The autosave's checkpoint on a Huge island (7 to 10 ms here) could move to the worker as well if a copy of the state is cheaper than serializing it.

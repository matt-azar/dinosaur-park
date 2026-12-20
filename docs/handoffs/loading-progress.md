# Loading bar shows real progress (item-198)

Status: open

Matt, 2026-12-20: in the Godot frontend the loading bar stood at 25%, jumped to 92% and stayed there. His log: a 41.8 s load of the Showcase with one 18.6 s frame after "Laying the turf" (`[loading] 256 cells, 6 frames incl. 3 in park, 41846 ms, longest 18594 ms`). The in-park frame rate is a separate thread.

## What the time was

Measured in the cloud (llvmpipe, Showcase, `tools/godot.sh --xvfb --showcase -- --staged_loading`). The Zig side opens and builds the park in about 1 s (`openPark` 15 ms for the Showcase, `Scene.load` 0.85-1 s, the first `Scene.draw` 2-3 s while models load). Everything else was GL shader compiles in the park's first frames: the 4 shader warm-up frames (`godot/scripts/shader_warm.gd`) took 23, 19, 0.7 and 15 s with a cold Mesa cache. In the Godot frontend the whole `Scene.enter` runs inside one Godot frame, so none of its `title.loading` calls are shown, and the warm-up frames ran after the loading screen had gone. The screen kept showing the last frame drawn, the 92% bar.

## Done

- `6ad3061b` the change below; a follow-up commit holds the route benchmark until the cover lifts.

- `src/godot.zig` `settle`: a park opened from the loading screen stays under it. The park is drawn (so Godot compiles behind the screen) but neither steps nor takes input, and a close quits as on the loading screen. Bar: 25% on the click (unchanged), 35% "Laying the turf" once the park is built, then 45% to 100% "Lighting the park" as host.gd reports the warm-up (`set_warm`). `settling()` tells host.gd. The `[loading]` line now counts these frames, so "longest" names the real slowest step.
- `src/view.zig`: `Scene.cover` draws the loading screen as the HUD layer (`title.loadingOver`, `loadingInterface` without clearing the mesh). Small edit in item-142's file.
- `godot/scripts/shader_warm.gd`: the same four states as before (other shadow mode, park's own, each with the warm-up lights on and off), but under the loading screen each state shows the park a few things at a time: specks first, then ground, cover and water chunks, sky, far trees, overlay, model slots. The camera and the sun see only `WARM_BIT | SHOWN_BIT` while warming. The batch doubles after a quick frame (under 120 ms, or under three usual warm frames on slow machines), drops to a quarter after a slow one, at most 64, and starts at 1 in each state. Lights join the shown layer: a light whose layer the camera does not see is not drawn, so without that nothing compiled lit (found when the reveal frame alone cost 14.6 s). Outside the loading screen (a preset change in play, or `--benchmark` without `--staged_loading`) each state is still one whole frame as before.
- `godot/scripts/host.gd`: reports the warm-up to Zig, passes `covered`, and the benchmark counts frames under the loading screen as start-up.

## Measured (cloud, llvmpipe, Showcase, High)

| | Before | After |
|---|---|---|
| Cold Mesa cache: bar updates | 3 | 69-102 |
| Cold: longest frame under the screen | 23.4 s | 5.8-8.5 s |
| Cold: time on the screen | 43 s, then a 15 s warm frame in the park | 81-84 s |
| Warm cache: time on the screen | 18.7 s, then a 12 s warm frame in the park | 21-42 s |
| Compile stalls over 1 s in the park's first seconds | several | none seen |

The total is longer in the cloud: each of the 70-100 warm frames also draws the park in software (200-700 ms a frame here), where Matt's GPU draws one in tens of ms. Not measured on Matt's machines (no mjapc runs, Matt 2026-12-20).

## Tests

- `zig build test`, `tests/run_all.sh -q`, `tests/godot_host.sh --m3-only`.
- Load timing: `tools/godot.sh --xvfb --mute --showcase -- --benchmark 60 --warmup 1 --staged_loading` and read the `[loading]` line. For a cold load first remove `~/.cache/mesa_shader_cache` and the profile's `shader_cache`.

## Left

- Matt to try a load on his own machine: does the bar move smoothly, and is the total time on the screen acceptable?
- Entering first person for the first time still compiled 13-15 s in the cloud before and after this change (the benchmark's "First time into first person" line), in both versions at times. Worth its own look.
- Review (independent subagent, 6ad3061b): no significant bug. Fixed: the route benchmark's timers waited for nothing under the loading screen (now step only once it lifts). Left, low: `--flow_check --staged_loading` on a real GPU may lose its welcome click to the cover's event drain; own-shadow caster twins are not batched (one long covered frame); a slot made mid-state can shift the reveal order by one frame.

# Frame rate after loading a park on mjapc

Status: done

Claude@cloud-fps (item-196), December 20, 2026. Matt's log from `mjapc` (Intel UHD, i7-10510U) in the Showcase map view at 1474x1030: High 8.9 fps, Medium 11 then 17-18 fps, GPU-bound, with a "render cpu 3678.7 ms" line that named the wrong bound.

## Done

- `5196765b` **`--gpucost [quit]`** (`godot/scripts/gpu_cost.gd`, hooked in `host.gd` `_process`): once a park is open and has settled 6 s, holds the view, turns vsync and the frame cap off, and times Godot's GPU timer with everything drawn, then with one part taken away at a time (sun shadows, ground, grass, water, solid models, cut-out models, far trees, sky, overlays), half 3D resolution, no 3D at all, and everything again (drift). Lines start with `[gpucost]`. `--gpucost_frames N` shortens it for software rendering. Run with `tools/godot.sh --showcase --size 1474x1030 --fixed-size --quality low -- --gpucost quit`.
- `098a4691` **Far trees read one baked view a pixel below High** (`zig_tree_far.gdshader` uniform `views`, set from the surface detail level in `host.gd` `_draw_far_trees`): the four-view blend of item-183 read 8 textures a pixel. Below High each pixel reads one of the same four views, picked by its weight against an interleaved gradient dither. High and Ultra keep the blend. Pictures at Medium differ by about 2/255 on average; crowns are slightly grainier up close.
- Review fixes (independent read of 098a4691): the one-view path takes its texture gradients from the nearest view, the same across a pixel quad (neighbors on different view planes made them jump, blurring crowns and thickening their cover), and picks x and y from two independent dithers so each view's share is its bilinear weight. Mean difference to the four-view picture at Medium is now 1.7/255. Crops in project files `agent-shots/2026-12-20-far-trees-one-view/`.
- `7af1cf64` The steady gradients read sharper mips and cost about 3 ms back on mjapc Low (31.6 ms), so the one-view path reads one mip coarser (30.5 ms, 2.0/255 from the four-view picture).
- `098a4691` **Frame report**: `diagnostics.gd` caps a frame's render CPU and GPU time at the frame's own length, so a timer glitch right after loading no longer reads "CPU-bound (render 3678 ms)".

## Measured (mjapc, Showcase map view, 1474x1030, GPU ms a frame)

| | before (5196765b) | after (098a4691) |
|---|---|---|
| Low | 36.7 (27 fps) | 28.4 (35 fps); 7af1cf64: 30.5 (33 fps) |
| Medium | 51.5 (19 fps) | 42.3 (24 fps) |
| High | 79.2 (13 fps) | not rerun (unchanged path) |

Parts after the change, Low / Medium: ground 9.4 / 12.0, far trees 4.6 / 6.0, solid models 3.1 / 5.6, water 1.8 / 3.0, sun shadows 0 / 2.9, cut-out models 0.1 / 2.0, grass and sky about 0, no 3D at all 3.2 / 3.7. Half 3D resolution saves 9.9 / 18.9, so the cost is mostly per pixel. High before: ground 18.5, cut-out models 16.9, solid models 12.5, sun shadows 10.5, water 5.4, far trees 4.4, half resolution 35.5 (High is 100% scale, 2x MSAA and glow).

## Choices made (unconfirmed by Matt)

- One view a pixel follows the Surface detail option (below High), not a new option.
- The probe holds the view where the player left it: compare runs only from the same start (the Showcase opens at the same camera).

## Noise

mjapc runs drift by up to 6 ms when the laptop heats up after back-to-back runs (the `all_again` line). Trust a run only when the drift is under about 1 ms, and rest the laptop between runs.

## Tests

- Showcase shots at Medium (overview and horizon) with four views vs one: mean difference 2.1/255 and 0.001/255.
- `tests/godot_host.sh --m3-only`: M3_CHECK PASS (the gate's FAIL is the container's missing sound card, as before).
- `--gpucost` in the cloud (llvmpipe) and on mjapc at Low, Medium, High.

## Left

- The ground is now the largest part (9-12 ms on Low/Medium on mjapc). `paintedGround` in `zig_ground.gdshader` is where to look; take one feature at a time and time it with `--gpucost`.
- The first seconds after a park opens still compile shaders on mjapc (one 2.4 s stall when the probe first turned sun shadows off; ShaderWarm covers the normal path).
- Medium on mjapc is not a target (AGENTS.md: Low holds 30 there). dellpc not measured.

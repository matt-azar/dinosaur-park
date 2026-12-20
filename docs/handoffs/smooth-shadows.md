# Shadows move smoothly with the sun (item-202)

Status: done

Matt, 2026-12-20: "Shadows seem to jump across the ground instead of moving smoothly." The flicker fix of the same day (df7b7988, [godot-look](godot-look.md)) held the light and stepped it every 0.5°, so shadows jumped about every 1.3 s at speed 1.

## Cause

Godot snaps a directional shadow map's texel grid in light space measured from the world's origin (`RendererSceneCull::_light_instance_setup_directional_shadow`, `Math::snapped(x_vec.dot(center) ± radius, unit)`, unit = 2 texels). The light's position is not used. Turning the light by an angle slides the grid under a point by the point's distance from the origin along the sun's rays times the angle. Every shadow edge's stair-steps then change, whether the shadow itself moves or not. Every rotating light does this, so turning freely flickers and stepping jumps.

## Done

- `host.gd` `_shadow_basis` / `lock_turn`: the light turns every frame, but only about the axis from the world's origin through the ground the view looks at (P, `SunShadow.look_point`). Such a turn keeps P's light-space x and y exact, so near P Godot's grid does not slide and shadows move only as they really move. Where P's direction from the origin lies near the sun's rays that turn is mostly a roll that swings the grid around P, so it is held to twice the sun's own step that frame (review finding, 2026-12-20). The part of the sun's motion such a turn cannot follow is left behind, up to `SUN_LAG_DEG` (1.5°), and taken up at `SUN_CATCH_DEG` (0.05°) a frame while the view moves. A view held still past the lag (about 10 s at speed 1 in the measured spot) slides the grid at a fraction of the old rate, never in a jump. A jump of the sun (time skip, load) resets the light. `--sun-lock 0` turns the light with the sun as before df7b7988. The sky disc and far trees keep the true sun.
- `sun_shadow.gd` (`--own-shadow`): its grid is snapped from an anchor near the view (moved when the look point is `ANCHOR_M` 24 m away), not from the origin, and each map has a fixed width snapped by whole texels. Godot's two-texel snapping of both edges changes the width now and then, which redrew every edge in one frame. `--shadow-anchor 0` snaps from the origin. The own shadow follows the true sun (no lag). `split_distances`, `view_aspect`, `view_tan_y`, `frustum_fit` and `look_point` are shared with `host.gd`.
- `godot/scripts/sun_lock_test.gd`: a day of frames at three points. The grid under P slides less than 1 mm while the lag is under its cap, the lag stays within 1.5° and no frame turns the light more than 0.1°, and with the view still a point 85 m from P slides less a frame than under a freely turning light (0.019-0.18 m against 0.050-0.59 m on the test's fast sun).

## Measured

llvmpipe, Showcase, Medium, 1280x720, camera `193,3.2266,83,35.96,-3.12,0.35`, world frozen, sun stepped by one frame's day fraction per shot (`views.py` and `diff.py` in project files `agent-shots/2026-12-20-smooth-shadows/`). Share of pixels changing by more than 8 between frames, sun fixed = 0.000%:

| Case | Mean | Worst frame |
|---|---|---|
| Godot, sun turning freely, speed 1 | 1.687% | 2.03% |
| Godot, first try (lattice steps keeping P exact) | 0.128% | 2.61% (step frames) |
| Godot, locked turn, speed 1 | 0.101% | 0.34% |
| Godot, sun turning freely, speed 4 | 5.70% | 5.98% |
| Godot, locked turn, speed 4 (300 frames) | 0.417% | 1.03% |
| same after the roll cap (100 frames) | 0.305% | 0.52% |
| same, last 60 frames (lag at its cap) | 0.87% | |
| Own shadow from the origin, speed 4 | 5.83% | 6.06% |
| Own shadow anchored, Godot's snapping | 0.89% | 6.31% (width change) |
| Own shadow anchored, fixed width | 0.78% | 1.10% |

Heat maps: `agent-shots/2026-12-20-smooth-shadows/flicker-heat.png`.

## Choices made (not confirmed by Matt)

- Shadows may lag the sun by up to 1.5°.
- P is the view ray taken down to sea level (no terrain query in the host), 4 m to half the shadow distance ahead.
- The lattice version (steps of whole grid units keep P exact without any lag) was dropped. Its steps were 0.27° on Medium from 36 m and showed as step frames.

## Review

Independent Claude subagent at 3ccc1fdf: the unbounded roll near dawn and dusk (fixed, test extended), the lock not reset at the title (fixed), the four-cascade own map has no spare texel at its edge (as before this change, left). The rest checked correct.

## Tests

- `godot --headless --path godot --script res://scripts/sun_lock_test.gd` prints `SUNLOCKTEST PASS`.
- `tests/run_all.sh -q`.
- Pictures: `tools/godot.sh --xvfb --mute --showcase --size 1280x720 --fixed-size --shots DIR --views VIEWS.json [-- --sun-lock 0 | --own-shadow]`, VIEWS from `views.py out.json CAM6 0 0.30 3.47e-5 200 1`.

## Left

- Not seen on a real GPU or in walk mode (one orthogonal map, same code path). On a GPU, check a still view at speed 1 and 4 and a slow pan.
- The four-cascade own map keeps no spare texel at its edge (as before).

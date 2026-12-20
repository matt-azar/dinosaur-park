# 0.5.0 M2: Godot host foundation

Status: done

Stage M2 of the [0.5.0 plan](godot-return.md). Implements all remaining Godot host calls and lifecycle flows so the full Zig game runs through Godot (`godot/`, GL Compatibility) on `dev` without touching `item-142`'s claimed paths (`src/world/`, `src/game/`, `src/presentation/`, `src/ui/`, `src/saves/`, `src/tests/`, `src/kernels/`, `src/view.zig`, `src/web/`, `src/web.zig`).

## Done

- `e947c3b2` Claimed `item-154`, closed `docs/handoffs/godot-trial.md`, opened this handoff.
- `99876e62` **Core M2 host foundation** (built across 4 disjoint parallel subagents):
  - `src/godot/gpu.zig`: packed UI + office atlas (`2048 × font.texture_height` RGBA8), live minimap (`image_data.detail` RGBA8), RG8 pasture texture (`pasture_scale`), immediate `releaseForShutdown()` cleanup.
  - `src/godot/inputdiff.zig`: runtime mirror of `src/integration/input_diff_test.zig` using `std.heap.smp_allocator` and runtime `std.Io` (zero `std.testing` imports).
  - `src/godot.zig`: empty-`save` Title Screen boot, staged loading plate (`immediate == 0`), exit-save retry mirroring `Scene.saveOnExit`, `shutdown()` cleanup, 500 ms FPS/submission sampling, real `SDL_TimeToDateTime` (Gregorian conversion with Godot's local UTC offset), real `SDL_OpenURL` (`file://`/`https://`/`http://` queued to `OS.shell_open`), clipboard, file dialog (`drop_file`), focus tracking, `AudioStreamGenerator` stereo `PackedVector2Array` pull, HUD/overlay/atlas/minimap/pasture getters, G2a/G2b/UI-hit helpers, and `camera()` expanded to 62 floats (`[60]` `at_title`/loading, `[61]` `pasture_scale`).
  - `godot/shaders/zig_hud.gdshader`: unshaded `canvas_item` shader with `blend_premul_alpha`, UV-encoded mode (`UV.x < -1.0` solid/shade, `[0, 1]` premultiplied art/minimap, `UV.x >= 1.5` text glyph with `-0.38` mip bias and edge sharpening).
  - `godot/shaders/zig_world_overlay.gdshader`: 3D dynamic overlay shader (`rain`, `tracks`, `dust`, cursors, walk marker, measure tubes, seabirds, litter, rooms, camp items).
  - `godot/shaders/zig_ground.gdshader` & `common.gdshaderinc`: title stage markers (`-6.0` discard, `-7.0` studio floor fading into `rgb(10, 15, 13)`), RG8 pasture convention documented.
  - `godot/project.godot`: renamed to `"Dinosaur Park"`.
  - `godot/scripts/host.gd` & `godot/scripts/host_checks.gd`: `CanvasLayer` HUD + `MeshInstance3D` world overlay, `AudioStreamGenerator` (`44100 Hz`, `0.1 s` buffer), full `KEY_MAP` + `physical_keycode` fallback, text input, clipboard, `FileDialog`, per-frame mouse capture sync, title studio lighting (keeping `terrain` visible for the studio floor), released-mesh slot RID freeing, `noise_tex` bound on `overlay_mat`, and automated `--inputdiff` / `--session_check` / `--flow_check` runners.
  - `tools/godot.sh` & `tests/godot_host.sh`: default Title Screen launch with `--showcase` wired, `--showcase`/`--headless`/`--mute`/`--inputdiff`/`--session-check`/`--flow-check`, missing-arg `need_arg()` check, PRIME env stripping on `--xvfb`/`--headless`, and automated M2 gate harness.
- `f9d75ae4` **Gate fixes and unpacked overlay normals:**
  - Switched `ParkHost.input` / `host.gd:_send` from `PackedFloat32Array` to **`PackedFloat64Array`** — fixed a latent M1 bug where IEEE-754 float32 (24-bit mantissa) truncated 32-bit SDL extended keycodes (`0x400000xx`: `F1`–`F8`, `Ctrl`, `CapsLock`, arrows, etc.).
  - Matched `runWindowTestStep()` to `src/view.zig:3325-3331` and `Scene.key` (`nextAnimal`, `pause + step`, `setSpeed(4)`, `overview`).
  - Added `world_overlay_normals4` (`ARRAY_CUSTOM1`) so Godot does not normalize track (`-10.0`, blood `normal.z > 1.5`) or dust (`-14.0`) UV/shape/age attributes.
- `d49637cf` Guarded `dayPhase()` when `!scene.active` (title screen before a park opens), synced `frame.cover_start`/`water_start`/`total` immediately in `uploadStatic()` (preventing stale previous-park ranges on return to title), guarded empty terrain slices in `host.gd`, and added `--capture_dir` / `--staged_loading` / `"key"` capture hooks.
- `ac2450c1` Stopped `AudioStreamPlayer` and cleared `stream` in `host.gd:_exit_tree()`, eliminating the `1 ObjectDB instance was leaked at exit` warning on real-GPU runs with audio enabled.
- Independent review fixes: dropped the extraneous `mods` argument from `host.text_input(...)` in `godot/scripts/host.gd`, handled `SDL_EVENT_QUIT` / `SDL_EVENT_WINDOW_CLOSE_REQUESTED` via `pending_close` in `src/godot.zig` (`src/web/sdl.zig` drops both and is claimed by `item-142`), added seed `text_input` typing and in-park `NOTIFICATION_WM_CLOSE_REQUEST` assertions in `godot/scripts/host_checks.gd`, and separated G2b Godot profile directories in `tests/godot_host.sh`.

## Measured

- **G2a (Input diff parity):** `G2A PASS (1380 cases, exact match)` — `diff -u .zig-cache/inputdiff/zig.tsv godot-inputdiff.tsv` is empty across all 23 states (SETUP + 59 keys = 1,380 cases) through Godot's real `InputEventKey -> push_input -> _input -> ParkHost.input -> sdl.event -> Scene` pipeline.
- **G2b (SDL vs Godot deterministic session checkpoint hashes, `showcase.save`):**
  - `--check`: `65b037a48cd93181c773da95912e2814ad397999bdfac5c707e00dbe48f20852` (exact match).
  - `--window-test`: `86918e041f16d39c4c9e13262b1e687769f4a39c4ad6caddb98dc1aef3c5293d` (exact match).
- **Flow check (Title -> New park 128 -> Seed `text_input` -> Welcome -> 30 frames -> HUD/minimap -> Pause -> Quick Save -> Title -> Continue -> digest match -> WM close request):**
  - `xvfb-run` (`llvmpipe`, `1280×720`, muted, staged loading): `FLOW_CHECK PASS pre=403e8299… post=403e8299…`, zero errors/warnings/leaks.
  - `dellpc` real GPU (`NVIDIA GeForce GTX 1660 Ti`, OpenGL 3.3.0 NVIDIA 620.85.02 Compatibility, **audio enabled**): `FLOW_CHECK PASS pre=2000331e… post=2000331e…`, zero errors, zero warnings, zero leaked RIDs or ObjectDB instances.
- **Visual captures (`1280×720`, `llvmpipe`, zero errors/warnings/leaks):**
  - `m2-title.png`: gold `DINOSAUR PARK` wordmark, museum buttons (`New park`, `Showcase park`, `Load park`, `Exercises`, `Missions`, `Settings`, `Credits`, `Quit`), studio-lit Ankylosaurus exhibit on dark floor.
  - `m2-loading.png`: Triceratops & calf boot illustration, gold wordmark, animated footprint trail, `Opening the park` / `25%`, rounded TIP card.
  - `m2-showcase-hud.png`: Showcase park at noon (`High`) with crisp top bar, left dock icons + `29` badge, Dave/Paula cards, build category bar, and live minimap with camera frustum cone (`zig_draws=166`, `godot_draws=275`, `primitives=3,842,546`).
  - `m2-finances-window.png`: Finances (`F6`) management window with Fraunces serif title, tabs, summary cards, signed currency rows, rounded parchment sheet, and scrollbar over the active park (`zig_draws=166`, `godot_draws=275`, `primitives=3,843,256`).
  - *(Also confirmed during testing: `F` opens the `Paths` flyout with all 5 crisp icons, fence warning toast, and 3D placement crosshair.)*

## Choices made

- **2D HUD color precision:** Godot 2D `ArrayMesh` `ARRAY_COLOR` stores unorm RGBA8 `[0, 1]`. Mode is carried in `ARRAY_TEX_UV` (`UV.x = -2.0` solid/shade with coverage in `COLOR.a`, `[0, 1]` premultiplied atlas art, `UV.x >= 1.5` text glyphs with `-0.38` mip bias).
- **Unpacked 3D overlay normals (`ARRAY_CUSTOM1`):** Preserves track UV/shape/blood-flag (`normal.z > 1.5`) and dust UV/age data without Godot normalizing `ARRAY_NORMAL`.
- **Float64 input bridge:** `ParkHost.input` uses `PackedFloat64Array` so 32-bit SDL extended keycodes (`0x400000xx`) pass lossless.
- **Runtime `inputdiff.zig`:** Mirrors `src/integration/input_diff_test.zig` using `std.heap.smp_allocator` and runtime `std.Io` so `zig build godot` has no `std.testing` dependency.
- **Separate G2b Godot invocations:** `tests/godot_host.sh` runs `check` and `window` in two clean Godot processes matching `./play --check` and `./play --window-test`.

## Workarounds

- **`deinitModels()` in `src/godot.zig`:** `models.Library.deinit()` calls `sdl.SDL_WaitForGPUIdle` / `SDL_ReleaseGPU*`, which are absent from `src/web/sdl.zig` (currently claimed by `item-142`), and `FarPose.reset` is private in `models.zig`. `deinitModels()` frees all CPU resources and calls `gpu.releaseMesh` cleanly inside `src/godot.zig`. Can fold into `model_gpu.zig` / `src/web/sdl.zig` once `item-142` merges.
- **Private `Scene` helpers mirrored:** `Scene.pinballRecord(false)` and `Scene.saveOnExit()` are private in `src/view.zig`, so their small bodies are mirrored inline in `src/godot.zig`.

## Tests

- `zig fmt --check src/godot.zig src/godot/gpu.zig src/godot/inputdiff.zig`: PASS.
- `zig build godot`: PASS.
- `zig build test-core`: PASS.
- `zig build test`: PASS (`9/9 steps succeeded; 1243/1243 tests passed`; `INPUTDIFF 1380 cases, 0 unexplained differences, 25 wording differences`).
- `tests/godot_host.sh`:
  - G2a: `G2A PASS (1380 cases, exact match)` (on `f9d75ae4`).
  - G2b: `G2B PASS` (`check` `65b037a4…`, `window` `86918e04…`, exact match on `f9d75ae4`).
  - Flow check: `FLOW_CHECK PASS` on both `xvfb` (`llvmpipe`, `d49637cf`) and `dellpc` GTX 1660 Ti with audio enabled (`ac2450c1`, zero errors, zero warnings, zero leaks).
- `flock suite.lock tests/run_all.sh -q`: PASS (`ENGINE PASS`).
- `./play --check "$U/trial/showcase.save" --models "$U/trial/models.dp" --mute`: PASS (`offscreen 800x450 tick=90241`).
- `tools/web.sh build --output "$U/tmp/web-check-m2" --showcase "$U/trial/showcase.save" --jobs 2`: PASS (`DinosaurPark-web.zip`, 173M).
- Unverified: `mjapc` Low run (waits for Matt per rule 5), macOS/Windows exports (M5), audible speaker listening test on `dellpc` (automated check verified stream init, frame pull, and leak-free shutdown).

## How Matt tries it

```sh
# Launch full game at the Title Screen (HUD, audio, New park, Showcase, Continue, Load)
./tools/godot.sh

# Jump straight into the Showcase park at High noon
./tools/godot.sh --showcase --quality high --noon

# Re-run the M2 automated gates (G2a, G2b, flow check)
./tests/godot_host.sh
```

## Left

- **M3:** Port 0.3.1's look across all material families (`surfaces.glsl` gate deck/garden beds, lagoon aqua glint, foliage crown translucency, shaded guest fill, effects/interiors/office) and move drawing policy (fixed draw ranges, far tree billboards, dinosaur screen-error LODs) to 0.3.1's.
- **M4:** Presets/speed tuning and loading-screen shader warm-up (~31.4 s cold start).
- **Follow-up after `item-142`:** Fold `deinitModels()` back into `model_gpu.zig` / `src/web/sdl.zig` and expose `saveOnExit` / `pinballRecord` if desired.

## Zig data the host dropped (audit 2026-12-20)

Matt asked why the clearer vehicle glass (c4dc14bb) never reached the game and what else had not. The glass factor was lost in `host.gd` (a Color for a vec4 dropped when the material is duplicated, fixed in ce839273). An audit of every commit since 2026-12-18 and of the Zig viewer against the Godot shaders found these, fixed in the commit after this note:
- "Nights in a reserve" was ignored: `camera.graphics.w` (`c[35]`) now picks 0.3.1's night share (0.55, 0.78, 0.95, 1.15) and sky darkening (`host.gd` `NIGHT_SHARES`).
- 3D resolution 125% drew at 100% (`scaling_3d_scale` was clamped to 1).
- Far trees never showed browsing or dying: `browse_tex` was never set. The far tree data now carries each tree's stripped leaves and strain (`ParkHost.farTreeData` lane 1); `browse_tex` and `tree_state` are gone.
- Lightning lights the cloud bank again (`sky.gdshader` `flash`), at night too.
- Paving and decks darken in rain (global `rain_amount`, `camera.weather.y`).
- Footprints are brown, not the contact-shadow blue-black.
- `tools/godot.sh` repacks `models.dp` when `data/game.json`, `data/models.py` or `tools/models.sh` changed, not only `assets/`.

Left on purpose: the glTF clamp flag (draw flag bit 0) is still ignored. 178 models ask for clamped textures; honoring it needs a clamped variant of every model shader (more shader compiles), and the effect is at most a thin line at texture edges. Lamp falloff exponents and the spot cone are not passed to Godot's lights, whose falloff differs anyway. Camera lanes the host recomputes the 0.3.1 way (fog, sky color, golden hour, sun strength, wind) are not read: a later Zig change to those will not reach the game. Verified with xvfb shots (showcase horizon, deep night Dark vs Very bright) and `tests/godot_host.sh --m3-only`.

# Dinosaur distance meshes and fences at distance (0.5.0)

Status: done

Item-160, Claude@cloud-ivb8, 2026-12-19. Matt's ask: the 0.4.0 analysis (godot-render-comparison.md) blamed the overview's extra triangles on sun shadows and dinosaurs without distance meshes, and he saw the same in 0.5.0.

## Done

- Dinosaurs get two more mesh levels (`far2/`, `far3/` in `data/scenery.dpz`, `tools/standalone/art/scenery_lods.py`), 450 to 2,166 triangles. `model_gpu.level_count` is 5 (`modelWithChain`). The Godot host picks any level by projected error (`policy.levelByError`); the SDL viewer and browser load only the first three, as before.
- Fences past `FENCE_FULL_R` use their distant level (level 2) in the Godot host, as 0.3.1's `_fence_far` did. Before they stopped at level 1.
- `simplify()` can report the error it reached (`reached=`).
- The rebake also refreshed `buildings/bus_stop` and `far/buildings/bus_stop`, stale since the shelter edit 31957ac3 (their digest no longer matched, so the bus stop drew at full detail).

## Measured

Showcase, 1280x720, fov 50, light 0.30, target (201, 12.5, 121), pitch 0.85, software rendering in the cloud. Godot primitives include the shadow pass. The HUD shows the Zig count (no shadow pass).

| View | Before | After | 0.3.1 |
|---|---|---|---|
| Medium 120 m | 694k (shadow 52k) | 516k | 0.91M |
| Medium 260 m | 816k (no shadow) | 608k | 0.62M |
| High 120 m | 1,136k (shadow 384k) | 892k | |
| High 260 m | 845k | 638k | |
| Ultra 120 m | 2,977k (shadow 1.90M) | 2,535k | |

By kind at Medium 120 m: dinosaurs 127k to 22k (38 animals), fences 214k to 150k. At 260 m fences 271k to 188k.

Shadows: 0.5.0 already uses 0.3.1's reaches (110 m Medium, 170 m High, 260 m Ultra) and casts nothing past them, so the 0.4.0 finding no longer applies on Medium. High and Ultra cast heavily because each instanced batch is drawn whole in every shadow split it touches (Ultra 1.7 times its casters).

Pictures (project files `distance-meshes/`): overview, 260 m and gates before and after (no visible change), and seven species at 12 to 80 m (`dinosaurs-before-after.jpg`, under 0.15% of pixels change by more than 15 levels).

## Choices made

- Distance levels at a third and an eighth of the distant target, stored error twice what was reached (matches the existing budgets' margin; with the bare reached error the pterosaur switched visibly early at 12 m).
- Fence distant level everywhere past the full-detail radius, shadow reach unchanged.

## Tests

- `zig test --dep sdl -Mroot=<file importing godot/policy.zig> -Msdl=src/web/sdl.zig` (levelByError test) passes.
- `zig build test`: 1,248 pass (one run of one binary failed once, then passed with the same seed). `tests/run_all.sh -q`: ENGINE PASS.
- `tests/godot_host.sh --skip-build --m3-only` and `--flow-only`: M3_CHECK and FLOW_CHECK pass; the strict error scan flags only the cloud's missing ALSA device. G2a's Godot run segfaults in the cloud on the baseline too; G2b needs the SDL viewer, which cannot be built here.
- Measure: `tools/godot.sh --xvfb --mute --shots DIR --views VIEWS.json` with the camera above; `--rendercount` for one view.

## Left

Review: independent subagent at afab3e0d found the offsets, level choice for levels 0 to 2, other users of the levels and the bake correct; one latent difference (a dinosaur with a near list but no far list lost its error-based level 1) is fixed in the follow-up commit.

1. Frame times on dellpc High and mjapc Low (not measured; the cloud renders in software).
2. High and Ultra shadow pass: split shadow-casting batches by cascade or by chunk so a batch is not drawn in every split.
3. Vehicles have no distance levels (75k at 260 m for 37 vehicles).

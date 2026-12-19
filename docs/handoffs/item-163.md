# Performance audit and preset frame rate

Status: open

December 19, 2026: Matt chose all five Medium options. They are on `dev` (Claude@cloud-cqalk8). Waiting for hardware timings. An independent read-only review of the Godot host change found no problems. It did not test an exported build.

Claude@cloud-gv19x5, December 19, 2026. Matt asked for a systematic performance audit written up in the repository, and for ways to raise frame rate on Low, Medium and High, noting the steep fall from Low to Medium. The findings are in the [performance audit](../performance-audit.md).

The audit was written on `claude/intelligent-ride-gv19x5` and rebased onto `dev` on December 19.

## Done

- `06733b88` Godot host: models read the clock from one global uniform, and a slot's multimesh buffer is sent only when its rows change.
- The audit document, from four read-only code audits (viewer, Godot frontend, simulation, presentation) and the measurements below.

- The five Medium options from the audit, Matt's call ("do all 5", December 19). Low, High and Ultra keep their look.
  1. The viewer's Medium sun shadow map is 1536² (`src/presentation/sun.zig`).
  2. 3D resolution has an 87.5% step and Medium uses it. Steps are eighths (`render_eighths` in `preferences.zig`), profile version 4 moves a saved 100% or 125% one step up so it keeps its value. Godot, the viewer and the browser read the same table.
  3. Medium draws to 320 m (Normal render distance), with a 2.0 px mesh error and a 45 m building near radius (`src/godot/policy.zig`, `VIEW_M` in `host.gd`).
  4. The three chip taps of the rock (the six-tap triplanar texture in Godot) and the reflected bank in the water are High and up (`zig_ground.gdshader`, `zig_water.gdshader` with `water_detail` 0 to 2, viewer `ground.glsl`; the viewer's bank was already High only).
  5. In the Godot frontend the terrain casts no sun shadow on Medium (`_terrain_cast` in `host.gd`). It still receives them.

## Measured

Cloud VM, four CPUs, no GPU. Full tables are in the audit.

- Headless simulation, ReleaseFast, four workers, 720 ticks: park 0.549 ms mean and 2.853 ms worst, reserve 0.941 ms mean and 2.493 ms worst, no tick over 33 ms.
- Godot 4.7 on llvmpipe, Showcase at 941 × 1030: Low to Medium multiplies submitted primitives by 1.94 to 3.26 and Medium to High by 1.49 to 2.08.
- Viewer on Lavapipe: Low to Medium multiplies software frame time by 2.37 to 2.76. Medium with shadows off costs 27 to 38% less. Medium at 75% scale costs 0 to 23% less.
- The Godot change: 12 shots byte-identical to the baseline, buffers sent per resting frame down from 68 to 206 to 0 to 2.

- Medium options, Godot 4.7 on llvmpipe, Showcase at 941 × 1030, light time 0.3, before (`dev` 5fb0d7e9) and after. Primitives fall 15 to 21% and draws 5 to 16%:

| Medium camera | Draws before / after | Primitives before / after | Pixels changed > 16/255 |
| --- | ---: | ---: | ---: |
| Avenue | 346 / 328 | 859,985 / 730,023 | 1.9% |
| Lagoon | 172 / 161 | 444,625 / 350,085 | 6.6% |
| Woodland | 168 / 154 | 264,602 / 230,824 | 5.8% |
| Overview (lagoon from 150 m) | 180 / 151 | 325,578 / 260,511 | 17.0% |

  High draws and primitives are unchanged, with no pixel over 16/255 different. Pictures: project files `agent-shots/2026-12-19-medium-preset/`. The overview's change is mostly the 320 m range: the farthest woods and buildings on the hill drop out and the bare slope shows, and the mountain in front loses its own shadows.

## Choices made

- `sun.zig` and `preferences.zig` are also claimed by item-142. The edits there are one constant and the scale table, outside that item's work (rule 13).
- The viewer's Low ground keeps its three face taps. Only the chip taps moved, so Medium matches Low there.

- No preset values changed. Every option that flattens the Low to Medium step changes how Medium looks, so they are listed for Matt in the audit.
- A single shadow cascade for Medium orbit views in the Godot frontend was tried and withdrawn. It saved 0 to 17% of primitives and visibly changed near shadows.
- Drawing opaque land without blending in the viewer was not attempted. The land vertex range also holds blended sky, sea and bridge kinds.
- The audit lives at `docs/performance-audit.md` because `docs/perf/` is claimed by item-162.

## Workarounds

- `tools/view.sh --shot` could not fetch its Debian packages here. The viewer was built against SDL 3.2.10 compiled from source with Ubuntu's glslc and Lavapipe.

## Tests

Medium options: `zig build test` (1,284 tests, UI diff with three accepted rows for the wider 87.5% box), `tests/run_all.sh -q`, before and after shots with the command below. `tests/godot_host.sh` stops at G2a with a Godot segfault in this container on `dev` before the change too.

```sh
tools/godot.sh --xvfb --mute --no-build --showcase --size 941x1030 --shots "$out" --views views.json   # 12 shots, cmp against baseline
tools/godot.sh --xvfb --mute --no-build --showcase --quality medium --size 640x480 --benchmark 4 --warmup 1   # live path, no script errors
tools/agents/status.sh --check-claims
```

No Zig source changed, so the Zig suites were not run.

## Left

- Frame times on `mjapc` and `dellpc` for the Godot change. Software rendering cannot show it.
- Whether the in-between preset is still wanted now that Medium is lighter.
- Whether 320 m is too short at Medium in the far orbit view (see the overview picture).
- The findings in the audit, in its suggested order. The shadow caster work in the viewer (V3, V4) is the largest measured lane that keeps the look.
- Merge this branch into `dev`.

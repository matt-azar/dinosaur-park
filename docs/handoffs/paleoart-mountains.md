# Mountain rock and cliff faces (codex-20)
Status: done

## Done

- 5e55b42 claimed the mountain surfaces.
- ac8cae4 captured the original terrain. Layer 3 projects straight down, stretching the dark crack pattern up steep faces. Curbs and small ground stones also use that paint.
- a83eed6 added cliff paint and slope-based projection to the existing terrain material. Updated the art audit.

## Measured

Codex on dellpc, GTX 1660 Ti, isolated Codex XDG folders as in assignments. S is `~/.cache/dinopark-agents/shots/codex-20`. Run `bash "$S/run" before` and `bash "$S/check" before` on the original revision. The camera circles the demo island's highest point at 1.65 m above ground, then looks down from two strategy views. Frames 0–9 at 10:48, 10–19 in evening light. Both scripts use the GPU lock and pick_gpu.

Repeat both commands with `after`, then run `bash "$S/sheets" after`. In `after-{0,1}-{0,10}.jpg` each pair shows original on the left and revision on the right. Low is 0 and Medium 1. All captures are 932 × 1005 at the same peak (430, 50.25, 214). In the bottom 400 rows across eight morning walking views, the fraction at or below 12% gray fell from 55.0% to 1.8% on Low and 54.5% to 5.6% on Medium (`bash "$S/luma"`). This crop excludes the bright sky.

One uncapped `--showcase --crowd=1000 --framecost=1000` per revision and preset, in ms. The engine and draw rows are from COST. The Medium difference includes 0.11 ms of guest work. These samples do not isolate the shader.

| Preset | Frame mean before → after | Max | Engine | Drawing |
|---|---|---|---|---|
| Low | 7.24 → 7.26 | 20.3 → 21.8 | 2.76 → 2.78 | 0.07 → 0.07 |
| Medium | 8.13 → 8.42 | 24.9 → 22.0 | 3.10 → 3.18 | 0.25 → 0.27 |

`--rendercount --nohud --rckinds=terrain` estimates terrain draws / thousands of triangles by removal. All matched except Medium exhibit, where the original scene drifted by 46k triangles during the count. Both versions counted 22 terrain objects there.

| Preset | Overview | Exhibit | Sweep | Low shot | Horizon | Walk |
|---|---|---|---|---|---|---|
| Low | 15/31 | 14/29 | 12/25 | 24/49 | 27/55 | 17/35 |
| Medium | 18/40 | 21/0 → 22/45 | 23/47 | 33/68 | 32/66 | 21/43 |

## Choices made

- Budget zero new draws, triangles or simulation work, one additional mipmapped ground layer and at most three texture samples in place of one on exposed rock. Keep road trim and clutter separate. No fal spend.
- Use the same stroke density as placed stones on a 256 px RGB tile (256 KiB with mipmaps). The first trial looked too striped. Shortened the horizontal repeat from 14 to 10 m, softened stroke contrast and broke up the beds with blocks and fractures. Tilt the seams in world space so they continue around corners and across chunks.
- Weight three projections by the fourth power of each normal component. Add 42% of the changing sky fill scaled by the existing rock mask. Leave the height field, geometry, normals, native weights and game rules untouched.

## Tests

- Original quick tier `tools/test/run_all.sh -q -j 4` passed 17/17.
- After changes, `tools/test/run_all.sh -q -j 4` passed 17/17 and `tools/test/run_all.sh -j 4 -k "terraintest|maptest|brushtest"` passed 3/3.

- Clean `godot --headless --path . --import` and both presets rendered without shader errors.
- `godot --headless --path . --fixed-fps 60 -- --demo --ticks=600` gave byte-identical TICKS lines before and after (habits=2449229189, money=252300).
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 117/117 in 9 min 14 s on a83eed6.

## Left

- The original angular skyline remains, and the nearest faces soften at grazing angles. A finer terrain mesh would be separate work.
- Rendercount reports one resource still in use at exit on both revisions. The normal capture and framecost runs are clean.

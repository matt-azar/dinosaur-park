# Water at walking distance (codex-21)
Status: done

## Done

- ea04788 claimed the water material and art notes.
- bc671f0 captured the original pond and showcase. In 1.2 m of water the original surface already masks 68% of the bottom before reflections and foam. Pinpoints of sun stand out even over nearby fish.
- 38dc4cd softened the reflected sky, normal slopes and sun glints in `water.gdshader`. Updated the style guide and water audit.

## Measured

Codex on dellpc, GTX 1660 Ti. Use the isolated Codex XDG folders from assignments and set `S=~/.cache/dinopark-agents/shots/codex-21`. Run `bash "$S/run" before` and `bash "$S/store" before` on the original revision. The first uses the demo flylook pond. The second uses the five showcase cameras at 10:48 and golden hour on Medium. Each locks the GPU.

Pond frames 0–5 show the 2.8 m basin. For frames 6–11 the capture script raises the floor to 1.2 m below the surface in memory. Frames 12–17 repeat that view in evening light. Each set has two 1.65 m bank views and a strategy view, then the same three with direct sunlight disabled to isolate shade on both presets.

Repeat both capture commands with `after`, then run `bash "$S/sheets" after`. In `after-{0,1}-{0,6,12}.jpg` each pair has the original on the left. Preset 0 is Low, 1 is Medium.

All pond captures were 932 × 1005. In frame 6, the share of the bottom 400 rows above 90% gray dropped from 1.13% on Low and 1.61% on Medium to zero on both (`bash "$S/glints" before after`). In frames 18–21, `bash "$S/contrast" before after` finds the largest mean drop in 8-bit gray over a 20 × 20 patch in the middle of the bank view when the fish are visible. In shade it rose from 3.52 to 5.12 on Low and 3.69 to 5.57 on Medium. In sun it rose from 14.49 to 22.76 and 26.81 to 43.69 respectively. Fish swim between runs, so the patch follows the silhouette.

Run `flock ~/.cache/dinopark-agents/suite.lock bash "$S/check" before` and repeat with `after`. One uncapped `--showcase --crowd=1000 --framecost=1000` run per preset and revision. Times in ms. Small differences in these whole-frame samples do not establish a speed change.

| Preset | Mean before → after | Max | Engine | Drawing |
|---|---|---|---|---|
| Low | 7.19 → 7.12 | 25.3 → 21.8 | 2.69 → 2.68 | 0.07 → 0.07 |
| Medium | 8.30 → 8.17 | 24.9 → 23.7 | 3.05 → 3.17 | 0.27 → 0.26 |

`--rendercount --nohud --rckinds=water` reported one draw and 0k triangles before and after for all six Low views and Medium sweep, low, horizon and walk. Medium overview drifted on both runs (0 → −1 draws) and exhibit drifted (0 → 1). The scene changed by up to 46k triangles while counting. The same single PlaneMesh in `main._add_water` serves all views.

## Choices made

- Queued the two fence kits and sliding gates next because the art audit rated them C and the player sees them along every exhibit.
- Budget zero added draws, triangles, texture reads or simulation work. Reuse the scrolling normal map and tune how it catches light. No fal spend.
- Keep the square-root color ramp. Square normalized depth for base opacity, now about 51% at 1.2 m and still 95% at 3 m. The first trial at 44% let too much sand through. A second with extra sky fill lost some deep teal. Keep the original fill. Roughness 0.34 and specular 0.2 spread and dim the highlights. The original texture works without a change to `tex.gd`.
- Compare the fish with the same water three frames later with fish hidden. The ripples keep moving, so these are approximate contrast measurements.

## Tests

- Original `tools/test/run_all.sh -q -j 4` passed 17/17.
- Revised `tools/test/run_all.sh -q -j 4` passed 17/17. `tools/test/run_all.sh -j 4 -k "terraintest|maptest|brushtest|fishtest"` matched and passed the three terrain, map and brush tests. Both presets rendered without shader errors.
- `godot --headless --path . --import` passed. `godot --headless --path . --fixed-fps 60 -- --demo --ticks=600` gave byte-identical TICKS lines (habits=2449229189, money=252300).
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 117/117 in 8 min 50 s on 38dc4cd.

## Left

- In deep water the fish still fade out. In full shade the visible detail is their silhouette.
- Rendercount reported a resource still in use at exit on both revisions.

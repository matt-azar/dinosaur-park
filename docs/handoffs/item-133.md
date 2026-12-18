# Distant scenery on Low and Medium
Status: done

## Done

Codex@cloud-b024 on Dinosaur Park 0.4.0-beta.1. Claims f447d455, e984d713, 451af188 and ad2222f7. Inspected the distant model path in Godot 0.3.1 at 0ac406c5. Commit 1f8f2468 reused the standalone renderer's indexed instance batches, including the web path. See [the rebuild and selection notes](../perf/standalone.md#distant-buildings-and-fence-posts).

## Measured

Matt reported 9.7 to 29.6 fps at 1710 × 1030 on Intel UHD CML GT2 in map view, Low, from a park at tick 121817. The cloud comparison uses the supplied Showcase recipe at tick 90226 with 161 lots, 30 animals and 212 guests. Mesa Lavapipe in software cannot establish the frame rate on the laptop.

Codex compared the old renderer from 469a1778 with the rendering change in 1f8f2468, using the same model pack, save, four workers and 1710 × 1030 output. Low rendered the 3D scene at 1283 × 773. The figures below use seven equally weighted views per preset. Triangle counts are for visible models, excluding the separate terrain mesh and shadow pass. Calls include shadow draws.

| Setting | Mean model triangles before | After | Reduction | Mean draws before | After |
| --- | ---: | ---: | ---: | ---: | ---: |
| Low | 1,484,714 | 853,984 | 42.5% | 111.0 | 116.0 |
| Medium | 1,721,338 | 1,063,926 | 38.2% | 212.7 | 228.1 |

On the default map view, Low went from 2,275,624 to 1,202,702 model triangles with the same 151 draws. Medium went from 2,276,888 to 1,203,966 and from 298 to 302 draws. The largest call increase was the Medium street shot, 232 to 270 draws with 31.2% fewer model triangles. All paired views retained the same visible instance counts. High and Ultra overview controls had identical pixels.

## Choices made

The bake covers 60 building models and the two fence posts. Together the distinct full models have 405,130 triangles, the distant versions have 131,330. The added data takes 617 KiB compressed and up to 1.50 MiB of extra GPU indices across all 62 models. The shared vertex buffers stay intact. Offscreen shadow casters stay at full detail. The existing custom Model detail setting controls eligibility.

Independent review found slight vertex color interpolation on some distant faces. In a separate six-view trial, weighting colors in the reducer added 24,213 triangles to the Low overview. Its mean absolute RGB error fell from 0.2957 to 0.2953 on the 0 to 255 scale. The number of pixels with any channel changing by over 15 went from 12,622 to 12,637. We kept the lighter mesh. The six-view trial compared each version with an original capture matching its population.

## Tests

- Used Zig 0.17.1 and the software SDK from `src/viewer/setup.sh --software` with isolated cache, profile and save. Ran `zig build test`, focused tests of the level reader and screen thresholds, and `node tests/web_renderer.mjs "$sdk"` with spirv-dis.
- Built the WebAssembly game with the flags from `tools/standalone/web/package.py`. Ran `python3 -B -m unittest discover -s tools/standalone -p test_release.py`.
- Regenerated `data/scenery.dpz` with meshoptimizer a225a57 and checked with `python3 -B tools/standalone/art/scenery_lods.py --park "$park" --check`. Verified the hashes and 88 surface ranges against the original pack and checked small parts and glass for identical indices.

- Ran `park-view --shot-list showcase.save --models models.dp --mute --threads 4 --views views.json --output frames --size 1710x1030 --frames 1` on both ReleaseFast builds. Used the default map, then the [fixed cameras](../perf/standalone-visual.md) overview, Town, above, street, fp_street and Horns. The Town and Horns shots used a 55° field of view. Logged the contributions of buildings and posts in a second run. The camera counts and pixel comparisons matched the release results. No asset failed to load.
- Ran `tools/standalone.sh source` on bfc91063 before rebasing on unrelated dispatch changes. Recreated the catalog, embedded models and HUD, verified the scenery bake and built the debug viewer using the software SDK. After rebasing, the renderer and bake matched exactly. On 1f8f2468, `zig build test -j2 --summary all` ran 708 tests successfully with the other three test steps cached. Checked the console separately for warm-up exclusion, averages and interval reset.
- Codex@cloud-scenery-review checked the integrated 1f8f2468 revision and found no blockers.

## Left

Intel frame delivery, continuous zoom and live browser visuals still need confirmation. Compare the model counts and frame times in the same saved map view on the Intel laptop when Matt runs it. The existing hardware qualification assignments remain open.

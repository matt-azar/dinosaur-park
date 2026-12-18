# Frame cost in busy parks
Status: done

**Low resolution correction, 2026-12-17.** Low again uses the shipping 75% scale after Matt rejected the image quality at 50%. The distant crowd meshes remain in use. Only the item-135 entry in the shared [change log](../engine-changes.md) was amended. The measurements below describe the original experiment. Only the fixed 75% comparison isolates the crowd change at the restored resolution.

The correction passed 30 focused tests and the web renderer checks. Six Showcase captures with software Vulkan at 1365 × 1030 confirmed 1024 × 773 on Low and native resolution on Medium. The Low close-up matched the original 75% image exactly. The on-foot view includes new staff uniforms from a separate change.

## Done

Codex@cloud-f136 on Dinosaur Park 0.4.0-beta.1. Claims 677cf22e and cd399f6c. Commit ba1e2a3e changes Low resolution, crowd rendering and the diagnostic line. Checked the Low settings, crowd motion and person shader in Godot 0.3.1 at 0ac406c5. The earlier [scenery work](item-133.md) was already present in the reported build.

## Measured

Matt reported 17.7 to 20.3 fps in a 1365 × 1030 Low map view on Intel UHD CML GT2 at 1×. Frames took 49.2 to 56.4 ms on average, against a 33.3 ms budget. The visible model count ranged from 1,087,640 to 1,168,632 triangles. The cloud baseline uses the original Showcase at tick 90226. Its starting camera drew 1,152,289 model triangles in 151 calls at the same window size. The separate static mesh had 202,560 triangles.

At the same camera the updated Low preset drew 1,006,755 model triangles, down 12.6%. Both draws included 3,337 instances and 151 calls. Pixel comparisons across the money and guest display, speed controls and minimap found identical interiors. The 3D scene has 55.6% fewer pixels.

The 18 character models have 14,664 triangles and reference 19,195 distinct vertices in total. Their distant meshes have 4,506 triangles and reference 6,056 distinct vertices. The compressed bundle grows by 19,093 bytes. Every previous building and post entry is byte-identical.

### Matched cameras

The ReleaseFast comparison used the earlier scenery build from item-133 and ba1e2a3e, the same model pack and save, and 1365 × 1030 output. All 11 pairs had equal visible instance counts. The High and Ultra overview controls produced identical images. In mixed views, nearby and distant people of the same type need two draws per surface. Model calls include the Medium shadow pass.

| Preset and view | Model triangles before | After | Calls before | After |
| --- | ---: | ---: | ---: | ---: |
| Low start | 1,152,289 | 1,006,755 | 151 | 151 |
| Low Town | 1,263,415 | 1,117,881 | 149 | 149 |
| Low overview | 795,429 | 711,279 | 116 | 116 |
| Low street | 698,612 | 611,458 | 125 | 141 |
| Low walk | 642,184 | 569,002 | 122 | 136 |
| Low Horns | 408,791 | 367,937 | 69 | 69 |
| Low above | 338,127 | 338,127 | 51 | 51 |
| Medium start | 1,153,237 | 1,007,703 | 302 | 302 |
| Medium walk | 922,955 | 866,711 | 242 | 269 |

A separate comparison held Low at 75% to isolate the crowd. Both versions had one fewer staff member in this run. All seven views matched in visible instance counts within this pair. The largest mean absolute RGB difference was 0.055 on a scale of 0 to 255, for the street view. The Horns and above images matched exactly.

### Software timing check

Ran the two ReleaseFast viewers serially with the HUD enabled, in original, changed, changed, original order. Used the default map, street at 56.52 m, and the default map on Medium in each process. Each value averages five full draws after the first frame, with GPU idle waits. Four Lavapipe threads rendered the scene. No other builds or tests ran concurrently.

| Camera | Original runs (ms) | Changed runs (ms) | Mean time reduction |
| --- | --- | --- | ---: |
| Low map | 1290.3, 887.4 | 711.5, 846.5 | 28.5% |
| Low street | 744.4, 496.3 | 512.3, 657.6 | 5.7% |
| Medium map | 2110.0, 1609.9 | 1826.3, 1755.9 | 3.7% |

Both Low map trials were faster. The street and Medium differences reversed with run order, so they provide no reliable evidence of a speedup. These are offscreen software timings. They cannot predict Intel GPU frame times.

## Choices made

- Low uses the existing 50% scale. A 1365 × 1030 window shades 683 × 515 pixels in the 3D pass, down from 1024 × 773. The full window still receives the final composite and interface. Medium keeps its native resolution.
- The two lower model detail settings can now use a second index list for the crowd. It retains the original vertex data, shader, motion, skin and clothing. Mesh reduction accounts for the encoded limb, weight and bending height. The selection uses projected error, visitor scale and hysteresis. The same selection applies to visible shadow casters. See the [selection and rebuild notes](../perf/standalone.md#distant-buildings-and-fence-posts).
- The log reports the last 3D target size separately from the window size and the interval averages.

## Workarounds if any

Saved Low settings now use 75% automatically. Saved Custom settings retain their values.

## Tests

- Used isolated data and a copy of Showcase with four workers, Zig 0.17.1 and software Vulkan. Rebuilt the index data with meshoptimizer a225a57 and ran `python3 -B tools/standalone/art/scenery_lods.py --park "$park" --check`. Checked the source digests, ranges and indices for 106 surfaces across 80 models against the model pack.
- Ran `node tests/web_renderer.mjs "$sdk"` with spirv-dis. Checked WebGL upload calls and the compiled shader interfaces.

- Ran `zig build test -j2 --summary all` with 710 tests passing and three test steps cached. Built the WebAssembly game with the flags in `tools/standalone/web/package.py`. The focused console and preferences harness passed all 17 checks against the shipped settings. The separate 75% control intentionally fails the test for the new 50% default.
- Ran `park-view --shot-list showcase.save --models models.dp --mute --threads 4 --views views.json --output frames --size 1365x1030 --frames 2` on the new ReleaseFast build. Used the [fixed cameras](../perf/standalone-visual.md) and the default starting view. Compared all 11 views against the previous ReleaseFast renderer. Also checked two HUD captures and eight successive street views with three ticks between them, approaching from 64 to 12 m. These matched in visibility and passed the viewer's simulation digest and repeated frame checks.
- Codex@cloud-scenery-review independently checked ba1e2a3e, including the crowd limbs, old entries, settings and ten views. No blockers. The error bound is in the rest pose. An extreme bend may still change a distant silhouette.

## Left

Verify actual frame delivery and zoom transitions on the Intel UHD laptop. Live browser performance also remains unverified.

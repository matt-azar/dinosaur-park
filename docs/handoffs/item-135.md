# Frame cost in busy parks
Status: open

## Done

Codex@cloud-f136 on Dinosaur Park 0.4.0-beta.1. Claims 677cf22e and cd399f6c. Checked the Low settings, crowd motion and person shader in Godot 0.3.1 at 0ac406c5. The earlier [scenery work](item-133.md) was already present in the reported build.

## Measured

Matt reported 17.7 to 20.3 fps in a 1365 × 1030 Low map view on Intel UHD CML GT2 at 1×. Frames took 49.2 to 56.4 ms on average, against a 33.3 ms budget. The visible model count ranged from 1,087,640 to 1,168,632 triangles. The cloud baseline uses the original Showcase at tick 90226. Its starting camera drew 1,152,289 model triangles in 151 calls at the same window size. The separate static mesh had 202,560 triangles.

At the same camera the updated Low preset drew 1,006,755 model triangles, down 12.6%. Both draws included 3,337 instances and 151 calls. Pixel comparisons across the money and guest display, speed controls and minimap found identical interiors. The 3D scene has 55.6% fewer pixels.

The 18 character models have 14,664 triangles and reference 19,195 distinct vertices in total. Their distant meshes have 4,506 triangles and reference 6,056 distinct vertices. The compressed bundle grows by 19,093 bytes. Every previous building and post entry is byte-identical.

## Choices made

- Low uses the existing 50% scale. A 1365 × 1030 window shades 683 × 515 pixels in the 3D pass, down from 1024 × 773. The full window still receives the final composite and interface. Medium keeps its native resolution.
- The two lower model detail settings can now use a second index list for the crowd. It retains the original vertex data, shader, motion, skin and clothing. Mesh reduction accounts for the encoded limb, weight and bending height. The selection uses projected error, visitor scale and hysteresis. The same selection applies to visible shadow casters. See the [selection and rebuild notes](../perf/standalone.md#distant-buildings-and-fence-posts).
- The log reports the last 3D target size separately from the window size and the interval averages.

## Workarounds if any

Low makes the world softer. Set 3D resolution to 75% after selecting Low to keep the previous scale and the lighter crowd. Saved Custom settings retain their values.

## Tests

- Used isolated data and a copy of Showcase with four workers, Zig 0.17.1 and software Vulkan. Rebuilt the index data with meshoptimizer a225a57 and ran `python3 -B tools/standalone/art/scenery_lods.py --park "$park" --check`. Checked the source digests, ranges and indices for 106 surfaces across 80 models against the model pack.
- Ran `node tests/web_renderer.mjs "$sdk"` with spirv-dis. Checked WebGL upload calls and the compiled shader interfaces.

## Left

Verify actual frame delivery and zoom transitions on the Intel UHD laptop. Software rendering only checks the workloads and images.

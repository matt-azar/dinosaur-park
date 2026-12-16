# Real 3D models and skeletal animation in the standalone engine

Status: open

## Done

Codex@cloud-6d6f claimed item-74 in `a7d36693`. Recorded the pre-model checksums. Added the viewer's common representation for indexed mesh surfaces, skin weights, bind transforms and animation clips. The shared layout landed in `c2c27445`. Added a bounded PNG reader with CRC validation and texture resampling. The PNG reader landed in `34afa489`. Both hosts can now call `native/src/pose_apply.zig` to blend tracks and write the skeleton. The shared bone writes landed in `98ee8c60`. Read the game's indexed GLB triangles, textures, skins, inverse binds and keyframes in Zig. The GLB reader landed in `3585aaa5`. Added camera culling, scenery placements and the guest and staff rig adapter. `56f4f63b` covers those placements and gait calculations. Added indexed GPU batches, mipmaps, joint transforms, clothing masks and transparent glazing. GPU code landed in `b3de19ab`. Bound the twelve original GLBs to the game's pose equations, including the walk and run tracks, biting, drinking, feeding, rest and foot placement. The live rig and its 484-case test landed in `b123b618`. Added the one-time model exporter and pack command. Shared the single-animal livestock drawing routine so the viewer can pose its own copy. `1ff57c14` shares the livestock pose. `24fc3d23` exports the art. Connected the cached model pack to the interactive, offscreen and editing modes, with fixed-camera PNG output and automatic stand-ins. Viewer and fixed camera changes landed in `ebc92524`. Added one shadow map for the loaded models. Leaf holes, animated limbs and moving people cast their actual silhouettes on the ground. `a334d614` adds the shadow pass. Extended the pack checks to cover all materials and missing files. `a11c89c2` verifies the complete pack. Released decoded geometry after each GPU upload, faded foreground trees and softened the brightest parts of the model shading. The follow camera now interpolates with the selected animal. On steeper ground, the skeleton tips about the hips and each leg solves for the ground relative to its own socket. Added a jaw clearance check to the same slope solver. Documented cached and standalone art, animation, recovery and the camera controls.

### Fixed cameras

All three plates use the demo and showcase exports made with `--crowd=350` at tick 239. [Camera list](engine-models/cameras.tsv) gives every target, distance, yaw and pitch in reading order. The comparison uses the same viewer twice, with the original stand-ins on the left and the model pack on the right. Individual frames came from the 1440 × 810 render target without the HUD. Every redraw matched its initial pixels. Here is the third pair.

```bash
engine/view.sh --shot showcase.park --models none --output before.png \
  --camera 107.5,2.55,123.31,10,-0.52,0.22
engine/view.sh --shot showcase.park --models models.dp --output after.png \
  --camera 107.5,2.55,123.31,10,-0.52,0.22
```

[![Four views with the original stand-ins and with real models](engine-models/comparison.jpg)](engine-models/comparison.jpg)

[![Twelve species in the demo and showcase parks](engine-models/species.jpg)](engine-models/species.jpg)

[![Buildings, guests, workers, livestock and vehicles](engine-models/park.jpg)](engine-models/park.jpg)

## Measured

Before adding models, captured 105 SHA-256 entries from the successful CLI and offscreen viewer checks. The demo and showcase were both captured at tick 239. Their 800 × 450 checks at tick 254 drew 68,772 and 119,112 actor triangles respectively.

Across 364 flat, 60 uphill and 60 downhill trials at 120 Hz, no viewer foot drift exceeded the game's matching measurement at the log's 0.1 mm precision. Worst horizontal and vertical motion during contact fell from 14.4 and 22.2 mm to 5.073 and 8.028 mm. With identical keys, the largest element difference in 72,600 skinning matrices against the game was 0.0000029.

A fresh `models.sh` export contains 12 authored and 122 converted GLBs, 161 PNGs, the 60-row building lookup and three attribution files. Total size is 170,622,448 bytes. The file SHA-256 is `df0acdde843460a7335442d7f43c3428202d60ee2a8394d497ff812d3cc44fe4`.

In an eight-second survey at 60 Hz, the 30 showcase animals provided 14,400 head and neck samples. The worst remaining dip was 7.75 cm at the underside of the raptor’s neck. Ankle errors above 10 cm fell from 1,416 to 546 in 28,123 contact samples.

The optional viewer build took 140.8 s on the loaded cloud host. Repeating it reused the linked executable and took 0.253 s. These times exclude renderer startup.

## Choices made

Keep glTF data in the viewer. Use the original dinosaur GLBs directly and export other Godot meshes to glTF once. The game and viewer share the pose math. Preserve all 65 authored limb keys per track. The game imports a reduced set at 30 Hz. The full set improved contact in the measured cases. See [engine changes](../engine-changes.md). The camera fades foliage only where the sightline to the subject intersects the trunk or crown, most strongly within 24 m. Zooming past 36 m restores all foliage.

## Tests

Before the change, all examples, both capture checks and the 120-entry source pack verification passed. The CLI root passed 324 tests in ReleaseSafe. The PNG tests passed in Debug and ReleaseSafe. Independent decoding of the 66 game PNGs matched Pillow across 101,695,488 pixels. The reader also passed 317 generated cases and 8,400 corrupt input trials. After sharing the pose code, the game passed all 18 quick tests, including NATIVETEST PASS, and eight focused checks for animals, rigs, people and threading. Verification IDs were `35507119c9d88619` and `ba2a7359e40c8658`. Six GLB tests passed in both modes. A separate decoder agreed on the first 134 GLBs, including 1,102,202 vertices, 2,962,983 indices, 169 surfaces and 24 clips. The reader survived 72,320 byte mutations. 347 CLI tests passed in Debug. Checked 8,397 SCN1 rows, 26 ENT1 vehicles, 898 fence sections, 21 gates and 12 bollards across demo, showcase and crowded. Palettes and types matched for all 2,702 guests. A temporary software Vulkan comparison of each of the 18 people against the game shaders measured 1,382,040 vertex poses. The largest position difference was 0.00000026 m. Across 1,581,120 shoe samples, the maximum difference in forward travel between frames was zero at f32 precision. The integrated demo passed the debug offscreen test. Its first frame used 65 distinct models without a load failure and left the world digest unchanged. The real-asset rig checks passed with all 12 rigs. The 75 combined tests passed in Debug, and the nine focused rig tests passed in ReleaseSafe. `engine/models.sh --check` reproduced all 299 files twice, with identical pack bytes and all 75 tests passing in ReleaseSafe. Khronos validation found zero errors or warnings across the 122 converted models. Independent checks covered 529,693 triangles and 72,252 projected texture coordinates. After the livestock and export changes the game passed all 18 quick tests and eight focused tests (`060e2e2078dd68d6` and `cb6495aa685f6f1f`). The viewer drew 4,192 of 4,192 demo placements and 2,878 of 2,878 showcase placements from models. Repeated draws at tick 239 matched pixel for pixel. A pack with a broken hadrosaur, invalid people mask and missing ranger vehicle gave exactly three warnings over the demo check. The other 62 models still loaded and the simulation digest stayed unchanged. A missing pack gave one warning and drew the original 68,772 actor triangles. The first integrated run passed operations, visitors, economy, construction, commands, editing, island generation and park replay with the viewer. All 105 save hashes matched the pre-model list (SHA-256 `557c2ec0bfebbc44a0790a93dd699edec3eac992e7d5e67ad9b4dde2941b8646`). Checked the sun projection, both software pipelines and 23 fixed-angle views at tick 239. `engine/models.sh --check demo.park` passed all 102 tests, including decoding all 134 models and 161 images, then passed the stock, damaged and absent pack cases. All six SPIR-V shaders passed `spirv-val --target-env vulkan1.0`. All 353 engine tests passed in Debug. The revised upload lifetime passed the demo and showcase checks. Fixed cameras covered close views through trees. The scene kept every tree in the shadow pass. Checked the follow camera at two fractional times and on boarding, hiding and reusing a slot. All 484 gait trials retained the same results. Another 48 cases exercised steeper slopes and transitions. Repeated the survey after the jaw fix, including a skinned raptor on a 1:1 bank. The final model export passed 108 ReleaseSafe tests and the intact, damaged and missing pack runs. Confirmed the four full-resolution comparison frames from the camera survey were byte-identical to separate launches of the release viewer. Released CLI and viewer passed 362 ReleaseSafe tests across both roots and 355 Debug tests. The source launcher used the same executable for different cameras. A deliberately changed shader selected a new SDK in a disposable checkout, and a deliberately invalid Zig source forced a failed rebuild as intended.

## Left

Record independent timings, finish comparing the game and example checksums and check the portable build. Some toes still clip uneven ground.
